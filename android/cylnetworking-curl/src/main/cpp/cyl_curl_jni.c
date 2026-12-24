// [EN] JNI bridge from CYLCurlEngine (Kotlin) to libcurl: one easy handle per request, run on the caller's thread.
// [CN] CYLCurlEngine 到 libcurl 的 JNI 桥：每个请求一个 easy handle，在调用线程上执行。
#include <jni.h>
#include <curl/curl.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>

typedef struct {
    atomic_int canceled;
    long connect_timeout_ms;
    long read_timeout_ms; // 0: no limit.
    int follow_redirects;
    int http3; // Try HTTP/3 first (only if this libcurl has it); off by default.
    void *ca_pem; // A copy, NULL for plain HTTP.
    size_t ca_size;
    struct curl_slist *connect_to; // CURLOPT_CONNECT_TO lines from the host mappings, or NULL.
    CURLM *multi; // The multi handle of the running transfer, for cancel to wake; guarded by cyl_wake_lock.
} cyl_handle;

typedef struct {
    char *data;
    size_t size;
    size_t capacity;
    int failed;
} cyl_buffer;

static size_t cyl_append(const char *chunk, size_t size, size_t count, void *user) {
    cyl_buffer *buffer = user;
    size_t length = size * count;
    if (length > (size_t) INT32_MAX - buffer->size) { // More than a Java array holds.
        buffer->failed = 1;
        return 0;
    }
    if (buffer->size + length > buffer->capacity) {
        // Doubled: growing by each chunk would copy a large body thousands of times.
        size_t capacity = buffer->capacity * 2 > buffer->size + length ? buffer->capacity * 2 : buffer->size + length;
        char *grown = realloc(buffer->data, capacity);
        if (grown == NULL) {
            buffer->failed = 1;
            return 0; // curl stops with CURLE_WRITE_ERROR.
        }
        buffer->data = grown;
        buffer->capacity = capacity;
    }
    memcpy(buffer->data + buffer->size, chunk, length);
    buffer->size += length;
    return length;
}

// ThrowNew and NewStringUTF take modified UTF-8 and abort on other bytes, and curl passes on raw bytes of a server's
// Location header: each byte of 0x80 and above becomes '?'.
static void cyl_ascii(char *text) {
    for (; *text != '\0'; text++) {
        if ((unsigned char) *text >= 0x80) *text = '?';
    }
}

static void cyl_throw(JNIEnv *env, const char *message) {
    char safe[CURL_ERROR_SIZE + 64];
    snprintf(safe, sizeof safe, "%s", message);
    cyl_ascii(safe);
    jclass type = (*env)->FindClass(env, "java/io/IOException");
    if (type != NULL) (*env)->ThrowNew(env, type, safe);
}

static jbyteArray cyl_bytes(JNIEnv *env, const cyl_buffer *buffer) {
    jbyteArray array = (*env)->NewByteArray(env, (jsize) buffer->size);
    if (array != NULL && buffer->size > 0) {
        (*env)->SetByteArrayRegion(env, array, 0, (jsize) buffer->size, (const jbyte *) buffer->data);
    }
    return array;
}

static jobject cyl_integer(JNIEnv *env, long value) {
    jclass type = (*env)->FindClass(env, "java/lang/Integer");
    if (type == NULL) return NULL;
    jmethodID valueOf = (*env)->GetStaticMethodID(env, type, "valueOf", "(I)Ljava/lang/Integer;");
    if (valueOf == NULL) return NULL;
    return (*env)->CallStaticObjectMethod(env, type, valueOf, (jint) value);
}

// [EN] Idle easy handles keep their open connections. A request takes a handle from this pool (or makes one), so one thread
// owns a handle and its connection cache at a time: libcurl does not support sharing a connection cache between threads
// that run at the same time. libcurl only reuses a connection whose TLS settings (CA, verification), host mapping and
// proxy match the new request. A pair also goes back after a failed request, with its connections and DNS cache cleared
// (cyl_keeps and cyl_run).
// [CN] 空闲的 easy handle 保留已打开的连接。请求从池中取一个 handle（没有则新建），同一时刻只有一个线程拥有该 handle 及其连接缓存
// （libcurl 不支持多线程同时共享连接缓存）。libcurl 只会复用 CA、校验设置、域名映射与代理都一致的连接；请求失败后这一对对象
// 也会放回池中，但先清空其连接与 DNS 缓存（见 cyl_keeps 与 cyl_run）。
#define CYL_POOL_MAX 8
// A handle idle this long is closed (the age after which curl itself no longer reuses a connection).
#define CYL_POOL_IDLE_SECONDS 118
// Open connections a multi handle keeps (curl_easy_perform keeps 5; a multi handle of its own only 2 per transfer).
#define CYL_MAX_CONNECTS 5L
// Resolver threads of a multi handle: with a few, unanswered queries make the next lookup wait (the iOS engine uses 64).
#define CYL_RESOLVE_THREADS 64L
// The open connections belong to the multi handle that ran the transfer, so the two are pooled together.
typedef struct {
    CURLM *multi;
    CURL *easy;
    time_t released;
} cyl_connection;
static cyl_connection cyl_pool[CYL_POOL_MAX];
static int cyl_pool_size;
static pthread_mutex_t cyl_pool_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t cyl_wake_lock = PTHREAD_MUTEX_INITIALIZER; // cyl_handle.multi

static struct timespec cyl_clock(void) {
    struct timespec now = {0};
#ifdef CLOCK_BOOTTIME
    clock_gettime(CLOCK_BOOTTIME, &now); // Counts the time the device sleeps.
#else
    clock_gettime(CLOCK_MONOTONIC, &now); // curl-host.sh on a Mac.
#endif
    return now;
}

// For the read timeout: time the device sleeps is not time the server was silent.
static int64_t cyl_millis(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (int64_t) now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static void cyl_close(cyl_connection connection) {
    if (connection.easy != NULL) curl_easy_cleanup(connection.easy);
    if (connection.multi != NULL) curl_multi_cleanup(connection.multi);
}

// The pooled handle, or a new one when it is NULL; NULL when that fails. TLS 1.2 is set as the minimum before anyone
// else sees it, on pooled ones too: curl_easy_reset in cyl_release clears it.
static CURL *cyl_easy(CURL *pooled) {
    CURL *easy = pooled != NULL ? pooled : curl_easy_init();
    if (easy == NULL) return NULL;
    curl_easy_setopt(easy, CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2); // NOSONAR TLS 1.2 is the minimum; known c:S4423 false positive.
    return easy;
}

// Both members are NULL when a new connection could not be made.
static cyl_connection cyl_acquire(void) {
    cyl_connection connection = {0};
    cyl_connection expired[CYL_POOL_MAX];
    int expired_count = 0;
    const time_t now = cyl_clock().tv_sec;
    pthread_mutex_lock(&cyl_pool_lock);
    int kept = 0;
    for (int i = 0; i < cyl_pool_size; i++) {
        if (now - cyl_pool[i].released > CYL_POOL_IDLE_SECONDS) expired[expired_count++] = cyl_pool[i];
        else cyl_pool[kept++] = cyl_pool[i];
    }
    cyl_pool_size = kept;
    if (cyl_pool_size > 0) connection = cyl_pool[--cyl_pool_size];
    pthread_mutex_unlock(&cyl_pool_lock);
    // Closing a connection can block, so outside the lock.
    for (int i = 0; i < expired_count; i++) cyl_close(expired[i]);
    connection.easy = cyl_easy(connection.easy);
    if (connection.easy == NULL) return (cyl_connection) {0}; // Only a new one can fail: there is no multi handle yet.
    if (connection.multi == NULL) {
        connection.multi = curl_multi_init();
        if (connection.multi == NULL) {
            cyl_close(connection);
            return (cyl_connection) {0};
        }
        curl_multi_setopt(connection.multi, CURLMOPT_MAXCONNECTS, CYL_MAX_CONNECTS);
#if LIBCURL_VERSION_NUM >= 0x081400 // 8.20.0
        // Without it curl_multi_cleanup waits for a hanging DNS lookup, which holds up cancel and the timeouts.
        curl_multi_setopt(connection.multi, CURLMOPT_QUICK_EXIT, 1L);
        curl_multi_setopt(connection.multi, CURLMOPT_RESOLVE_THREADS_MAX, CYL_RESOLVE_THREADS);
#endif
    }
    return connection;
}

static void cyl_release(cyl_connection connection, int reusable) {
    if (reusable) {
        curl_easy_reset(connection.easy); // clears the options; the multi handle keeps the open connections
        connection.released = cyl_clock().tv_sec;
        pthread_mutex_lock(&cyl_pool_lock);
        if (cyl_pool_size < CYL_POOL_MAX) {
            cyl_pool[cyl_pool_size++] = connection;
            connection = (cyl_connection) {0};
        }
        pthread_mutex_unlock(&cyl_pool_lock);
    }
    cyl_close(connection);
}

// The read timeout of one transfer. It runs from the moment a connection is ready for the request (also after a
// redirect) and restarts with every byte sent or received; before that the connect timeout applies.
typedef struct {
    CURL *easy;
    int connected;
    long redirects; // CURLINFO_REDIRECT_COUNT when the connection became ready.
    long resolved;  // CURLINFO_REDIRECT_COUNT when the last lookup was over; -1 while one may be running.
    curl_off_t bytes;
    int64_t last_byte_millis;
} cyl_read_clock;

// A name is about to be looked up (also to replace a dead connection): the read timeout stops.
static int cyl_resolver_starts(void *resolver_state, void *reserved, void *user) {
    (void) resolver_state; (void) reserved;
    cyl_read_clock *clock = user;
    clock->connected = 0;
    clock->resolved = -1;
    return 0;
}

// A new socket: curl connects again (a redirect, or a reused connection that was dead), so the read timeout stops
// until that connection is ready. It has an address, so the lookup is over.
static int cyl_socket_opened(void *user, curl_socket_t socket, curlsocktype purpose) {
    (void) socket; (void) purpose;
    cyl_read_clock *clock = user;
    clock->connected = 0;
    curl_easy_getinfo(clock->easy, CURLINFO_REDIRECT_COUNT, &clock->resolved);
    return CURL_SOCKOPT_OK;
}

static int cyl_connected(void *user, char *remote_ip, char *local_ip, int remote_port, int local_port) {
    (void) remote_ip; (void) local_ip; (void) remote_port; (void) local_port;
    cyl_read_clock *clock = user;
    clock->connected = 1;
    curl_easy_getinfo(clock->easy, CURLINFO_REDIRECT_COUNT, &clock->redirects);
    clock->resolved = clock->redirects;
    clock->last_byte_millis = cyl_millis();
    return CURL_PREREQFUNC_OK;
}

// Milliseconds left before the read timeout, or 1000 while it is not running.
static int64_t cyl_read_time_left(cyl_read_clock *clock, const cyl_buffer *headers, long timeout_ms) {
    long redirects = 0;
    curl_easy_getinfo(clock->easy, CURLINFO_REDIRECT_COUNT, &redirects);
    if (timeout_ms <= 0 || !clock->connected || redirects != clock->redirects) return 1000;
    curl_off_t received = 0;
    curl_off_t sent = 0;
    curl_easy_getinfo(clock->easy, CURLINFO_SIZE_DOWNLOAD_T, &received);
    curl_easy_getinfo(clock->easy, CURLINFO_SIZE_UPLOAD_T, &sent);
    const curl_off_t bytes = received + sent + (curl_off_t) headers->size;
    const int64_t now = cyl_millis();
    if (bytes != clock->bytes) {
        clock->bytes = bytes;
        clock->last_byte_millis = now;
    }
    return clock->last_byte_millis + timeout_ms - now;
}

// Whether the pair may go back to the pool. Its multi handle owns the resolver threads, so one that is kept is never
// joined by cancel and leaves no thread behind for every failed call. It is closed, with CURLMOPT_QUICK_EXIT, only when
// a lookup may still be running: the request ended before the current host (also after a redirect) had a socket or a
// ready connection, and not with a failed lookup.
static int cyl_keeps(const cyl_read_clock *clock, CURLcode result) {
    long redirects = 0;
    curl_easy_getinfo(clock->easy, CURLINFO_REDIRECT_COUNT, &redirects);
    return result == CURLE_OK || result == CURLE_COULDNT_RESOLVE_HOST || clock->resolved == redirects;
}

// curl_easy_perform would not do: libcurl calls the progress callback only once the connection is up, so cancel could
// not stop DNS, connect or the TLS handshake. This loop looks at the flag on every turn and cancel wakes the poll.
static CURLcode cyl_run(cyl_connection connection, cyl_handle *handle, const cyl_buffer *headers, char *error, int *keep) {
    if (atomic_load(&handle->canceled)) return CURLE_ABORTED_BY_CALLBACK;
    cyl_read_clock clock = {.easy = connection.easy, .resolved = -1};
    curl_easy_setopt(connection.easy, CURLOPT_RESOLVER_START_FUNCTION, cyl_resolver_starts);
    curl_easy_setopt(connection.easy, CURLOPT_RESOLVER_START_DATA, &clock);
    curl_easy_setopt(connection.easy, CURLOPT_PREREQFUNCTION, cyl_connected);
    curl_easy_setopt(connection.easy, CURLOPT_PREREQDATA, &clock);
    curl_easy_setopt(connection.easy, CURLOPT_SOCKOPTFUNCTION, cyl_socket_opened);
    curl_easy_setopt(connection.easy, CURLOPT_SOCKOPTDATA, &clock);
    if (curl_multi_add_handle(connection.multi, connection.easy) != CURLM_OK) return CURLE_FAILED_INIT;
    pthread_mutex_lock(&cyl_wake_lock);
    handle->multi = connection.multi;
    pthread_mutex_unlock(&cyl_wake_lock);
    CURLcode result = CURLE_OK;
    int running = 1;
    while (running && result == CURLE_OK) {
        if (atomic_load(&handle->canceled)) {
            result = CURLE_ABORTED_BY_CALLBACK;
        } else if (curl_multi_perform(connection.multi, &running) != CURLM_OK) {
            result = CURLE_RECV_ERROR;
        } else if (running) {
            const int64_t left = cyl_read_time_left(&clock, headers, handle->read_timeout_ms);
            if (left <= 0) {
                snprintf(error, CURL_ERROR_SIZE, "read timeout: no data for %ld ms", handle->read_timeout_ms);
                result = CURLE_OPERATION_TIMEDOUT;
            } else if (curl_multi_poll(connection.multi, NULL, 0, left < 1000 ? (int) left : 1000, NULL) != CURLM_OK) {
                result = CURLE_RECV_ERROR;
            }
        }
    }
    if (!running) {
        int queued = 0;
        const CURLMsg *message;
        while ((message = curl_multi_info_read(connection.multi, &queued)) != NULL) {
            if (message->msg == CURLMSG_DONE) result = message->data.result;
        }
    }
    pthread_mutex_lock(&cyl_wake_lock);
    handle->multi = NULL;
    pthread_mutex_unlock(&cyl_wake_lock);
    *keep = cyl_keeps(&clock, result);
    curl_multi_remove_handle(connection.multi, connection.easy);
#ifdef CURLMNWC_CLEAR_ALL // Older headers (curl-host.sh can build against them) do not have it.
    // After a failure the connections and the DNS cache may be bad: curl keeps a silent or resetting HTTP/2 connection
    // (only one that is not multiplexed is closed), and a failed lookup or a dead address stays cached.
    if (result != CURLE_OK) curl_multi_setopt(connection.multi, CURLMOPT_NETWORK_CHANGED, CURLMNWC_CLEAR_ALL);
#endif
    return result;
}

JNIEXPORT jint JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void) vm; (void) reserved;
    curl_global_init(CURL_GLOBAL_DEFAULT);
    return JNI_VERSION_1_6;
}

JNIEXPORT jlong JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_create(JNIEnv *env, jclass type) {
    (void) env; (void) type;
    cyl_handle *handle = calloc(1, sizeof(cyl_handle));
    if (handle != NULL) handle->read_timeout_ms = 60000;
    return (jlong) (intptr_t) handle; // 0 when out of memory: Kotlin throws.
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_setReadTimeout(const JNIEnv *env, jclass type, jlong handle, jlong millis) {
    (void) env; (void) type;
    ((cyl_handle *) (intptr_t) handle)->read_timeout_ms = (long) millis;
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_cancel(JNIEnv *env, jclass type, jlong handle) {
    (void) env; (void) type;
    cyl_handle *state = (cyl_handle *) (intptr_t) handle;
    atomic_store(&state->canceled, 1);
    pthread_mutex_lock(&cyl_wake_lock);
    if (state->multi != NULL) curl_multi_wakeup(state->multi);
    pthread_mutex_unlock(&cyl_wake_lock);
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_destroy(JNIEnv *env, jclass type, jlong handle) {
    (void) env; (void) type;
    cyl_handle *state = (cyl_handle *) (intptr_t) handle;
    free(state->ca_pem);
    curl_slist_free_all(state->connect_to);
    free(state);
}

// Returns 0 with a Java exception pending when a line cannot be added: a shorter list would silently drop headers or
// host mappings.
static int cyl_string_list(JNIEnv *env, jobjectArray headers, struct curl_slist **out) {
    struct curl_slist *list = NULL;
    *out = NULL;
    jsize count = (*env)->GetArrayLength(env, headers);
    for (jsize i = 0; i < count; i++) {
        jstring line = (jstring) (*env)->GetObjectArrayElement(env, headers, i);
        const char *chars = (*env)->GetStringUTFChars(env, line, NULL);
        if (chars == NULL) { // GetStringUTFChars has thrown OutOfMemoryError.
            curl_slist_free_all(list);
            return 0;
        }
        struct curl_slist *next = curl_slist_append(list, chars);
        (*env)->ReleaseStringUTFChars(env, line, chars);
        (*env)->DeleteLocalRef(env, line);
        if (next == NULL) {
            curl_slist_free_all(list);
            cyl_throw(env, "out of memory");
            return 0;
        }
        list = next;
    }
    *out = list;
    return 1;
}

// The options of one request, kept in the handle for perform.
JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_configure(
        JNIEnv *env, jclass type, jlong handle, jlong connect_timeout_ms, jint flags, jbyteArray ca_pem, // NOSONAR: c:S995, JNI fixes the parameter types
        jobjectArray connect_to) {
    (void) type;
    cyl_handle *state = (cyl_handle *) (intptr_t) handle;
    state->connect_timeout_ms = (long) connect_timeout_ms;
    state->follow_redirects = (flags & 1) != 0; // CYLCurlNative.FOLLOW_REDIRECTS
    state->http3 = (flags & 2) != 0; // CYLCurlNative.HTTP3
    // A second call replaces the first one.
    curl_slist_free_all(state->connect_to);
    state->connect_to = NULL;
    if (connect_to != NULL && !cyl_string_list(env, connect_to, &state->connect_to)) return;
    free(state->ca_pem);
    state->ca_pem = NULL;
    state->ca_size = 0;
    if (ca_pem == NULL) return;
    jsize size = (*env)->GetArrayLength(env, ca_pem);
    state->ca_pem = malloc((size_t) size);
    if (state->ca_pem == NULL) {
        cyl_throw(env, "out of memory");
        return;
    }
    (*env)->GetByteArrayRegion(env, ca_pem, 0, size, state->ca_pem);
    state->ca_size = (size_t) size;
}

JNIEXPORT jstring JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_version(JNIEnv *env, jclass type) {
    (void) type;
    return (*env)->NewStringUTF(env, curl_version());
}

// Puts the percent-decoded part into *out, which stays NULL when the URL has none. 0 when it cannot be passed on: an
// option is a C string, so a NUL cannot. CURLU_URLDECODE would refuse every control character.
static int cyl_url_part(CURL *curl, const CURLU *url, CURLUPart part, CURLUcode none, char **out) {
    char *raw = NULL;
    const CURLUcode code = curl_url_get(url, part, &raw, 0);
    if (code != CURLUE_OK) return code == none;
    int length = 0;
    *out = curl_easy_unescape(curl, raw, 0, &length);
    curl_free(raw);
    return *out != NULL && memchr(*out, 0, (size_t) length) == NULL;
}

// libcurl 8.24.0 takes the login of each hop from that hop's URL, so an absolute Location to the same origin would lose it.
// Given as options it goes on to the same origin, and only there. A login with %00 is left to the URL.
static void cyl_set_login(CURL *curl, const char *url) {
    CURLU *parts = curl_url();
    char *user = NULL;
    char *password = NULL;
    if (parts != NULL && curl_url_set(parts, CURLUPART_URL, url, 0) == CURLUE_OK &&
        cyl_url_part(curl, parts, CURLUPART_USER, CURLUE_NO_USER, &user) &&
        cyl_url_part(curl, parts, CURLUPART_PASSWORD, CURLUE_NO_PASSWORD, &password) && (user != NULL || password != NULL)) {
        curl_easy_setopt(curl, CURLOPT_USERNAME, user != NULL ? user : "");
        curl_easy_setopt(curl, CURLOPT_PASSWORD, password != NULL ? password : "");
    }
    curl_free(user);
    curl_free(password);
    curl_url_cleanup(parts);
}

typedef struct {
    cyl_buffer *headers;
    CURL *easy;
} cyl_header_sink;

// Whether a Location line names a login of its own.
static int cyl_location_has_login(const char *line, size_t length) {
    if (length <= 9 || strncasecmp(line, "location:", 9) != 0) return 0;
    size_t at = 9;
    while (at < length && (line[at] == ' ' || line[at] == '\t')) at++;
    const size_t value = at;
    while (at < length && strchr("/?#", line[at]) == NULL && line[at] != ':') at++; // The scheme, if there is one.
    const int has_scheme = at < length && line[at] == ':';
    at = has_scheme ? at + 1 : value;
    // libcurl reads an authority after one to three slashes; without a scheme a single slash starts a path.
    int slashes = 0;
    while (slashes < 3 && at < length && line[at] == '/') {
        at++;
        slashes++;
    }
    if (slashes < (has_scheme ? 1 : 2)) return 0;
    while (at < length && strchr("@/?#\r\n", line[at]) == NULL) at++; // '@' first: the authority names a login.
    return at < length && line[at] == '@';
}

// Collects the header lines. A Location with a login of its own takes the options away, which would win over it.
static size_t cyl_header(const char *line, size_t size, size_t count, void *user) {
    const cyl_header_sink *sink = user;
    if (cyl_location_has_login(line, size * count)) {
        curl_easy_setopt(sink->easy, CURLOPT_USERNAME, NULL);
        curl_easy_setopt(sink->easy, CURLOPT_PASSWORD, NULL);
    }
    return cyl_append(line, size, count, sink->headers);
}

// A server that resets a reused connection while the body is being sent ends libcurl 8.24.0 with CURLE_SEND_ERROR, which
// it does not retry (only CURLE_RECV_ERROR). It can be sent once more on a new connection when no byte of an answer came,
// no redirect was followed and the body was not read to its end: on HTTP/2 the same error can come after the whole body
// was delivered, and the server would get the request twice.
static int cyl_upload_was_cut(CURL *curl, CURLcode code, size_t answered, curl_off_t body_size) {
    long new_connections = 0;
    long redirects = 0;
    curl_off_t sent = 0;
    return code == CURLE_SEND_ERROR && answered == 0 &&
           curl_easy_getinfo(curl, CURLINFO_NUM_CONNECTS, &new_connections) == CURLE_OK && new_connections == 0 &&
           curl_easy_getinfo(curl, CURLINFO_REDIRECT_COUNT, &redirects) == CURLE_OK && redirects == 0 &&
           curl_easy_getinfo(curl, CURLINFO_SIZE_UPLOAD_T, &sent) == CURLE_OK && sent < body_size;
}

static void cyl_set_options(CURL *curl, const cyl_handle *handle) {
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, ""); // Every encoding libcurl can decode; the body is decoded.
    curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, (long) CURL_HTTP_VERSION_2TLS);
    // HTTP/3 with curl's own fallback to HTTP/2 or 1.1; a libcurl built without HTTP/3 refuses the option, and HTTP/2 stays.
    if (handle->http3) curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, (long) CURL_HTTP_VERSION_3);
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
    if (handle->follow_redirects) {
        // CURLFOLLOW_OBEYCODE (2), not FIRSTONLY (3): a 307 or 308 keeps the method (also a custom one such as PUT or DELETE),
        // a 303 becomes GET. Older libcurl (before 8.13) reads any non-zero value as "follow".
        curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 2L);
        curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 20L); // The same limit as OkHttp.
    }
    if (handle->connect_timeout_ms > 0) curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, handle->connect_timeout_ms);
    if (handle->ca_pem != NULL) {
        struct curl_blob blob = {handle->ca_pem, handle->ca_size, CURL_BLOB_COPY}; // The cached connection outlives this handle (and its engine).
        curl_easy_setopt(curl, CURLOPT_CAINFO_BLOB, &blob);
    }
    // HTTPDNS: connect to the mapped address; the URL's host name stays the Host header, SNI and certificate name.
    if (handle->connect_to != NULL) curl_easy_setopt(curl, CURLOPT_CONNECT_TO, handle->connect_to);
}

// curl does not copy the body: body must stay valid until the transfer ends.
static void cyl_set_method(CURL *curl, const char *method, const jbyte *body, jsize body_size) {
    if (strcmp(method, "HEAD") == 0) {
        curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
    } else if (strcmp(method, "GET") != 0) {
        if (body != NULL) {
            curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t) body_size);
            curl_easy_setopt(curl, CURLOPT_POSTFIELDS, (const char *) body);
        }
        if (strcmp(method, "POST") != 0) curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, method);
    }
}

// False, leaving the array as it is, when the element could not be allocated.
static int cyl_set(JNIEnv *env, jobjectArray array, jsize index, jobject element) {
    if (element == NULL) return 0;
    (*env)->SetObjectArrayElement(env, array, index, element);
    (*env)->DeleteLocalRef(env, element);
    return 1;
}

static jobjectArray cyl_response(JNIEnv *env, CURL *curl, const char *url,
                                 const cyl_buffer *headers, const cyl_buffer *body) {
    long status = 0;
    long version = 0;
    char *final_url = NULL;
    curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
    curl_easy_getinfo(curl, CURLINFO_HTTP_VERSION, &version);
    curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &final_url);
    jobjectArray result = (*env)->NewObjectArray(env, 5, (*env)->FindClass(env, "java/lang/Object"), NULL);
    if (result == NULL) return NULL;
    // Each element can fail to allocate; the JVM has then thrown OutOfMemoryError, and no further JNI call that can
    // allocate is allowed (it would abort the process). So one at a time, and the large arrays last.
    if (!cyl_set(env, result, 0, cyl_integer(env, status))) return NULL;
    if (!cyl_set(env, result, 4, cyl_integer(env, version))) return NULL;
    char *shown_url = strdup(final_url != NULL ? final_url : url);
    if (shown_url == NULL) {
        cyl_throw(env, "out of memory");
        return NULL;
    }
    cyl_ascii(shown_url);
    const int url_set = cyl_set(env, result, 1, (*env)->NewStringUTF(env, shown_url));
    free(shown_url);
    if (!url_set) return NULL;
    if (!cyl_set(env, result, 2, cyl_bytes(env, headers))) return NULL;
    if (!cyl_set(env, result, 3, cyl_bytes(env, body))) return NULL;
    return result;
}

static void cyl_throw_curl(JNIEnv *env, CURLcode code, const char *detail) {
    char message[CURL_ERROR_SIZE + 64];
    snprintf(message, sizeof message, "curl error %d: %s", (int) code,
             detail[0] != '\0' ? detail : curl_easy_strerror(code));
    cyl_throw(env, message);
}

// Returns {Integer status, String final URL, byte[] raw header lines, byte[] body, Integer CURL_HTTP_VERSION_*},
// or throws IOException ("Canceled" after cancel).
JNIEXPORT jobjectArray JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_perform(
        JNIEnv *env, jclass type, jlong handle_value, jstring url, jstring method, jobjectArray headers,
        jbyteArray body) {
    (void) type;
    cyl_handle *handle = (cyl_handle *) (intptr_t) handle_value;
    const cyl_connection connection = cyl_acquire();
    CURL *curl = connection.easy;
    if (curl == NULL) {
        cyl_throw(env, "curl init failed");
        return NULL;
    }
    char error[CURL_ERROR_SIZE] = {0};
    cyl_buffer received_headers = {0};
    cyl_buffer received_body = {0};
    jobjectArray result = NULL;

    const char *url_chars = (*env)->GetStringUTFChars(env, url, NULL);
    const char *method_chars = (*env)->GetStringUTFChars(env, method, NULL);
    jbyte *body_bytes = body != NULL ? (*env)->GetByteArrayElements(env, body, NULL) : NULL;
    jsize body_size = body != NULL ? (*env)->GetArrayLength(env, body) : 0;
    struct curl_slist *header_list = NULL;
    int keep = 1; // Nothing ran yet, so the pair is as it came.
    // After an allocation failure the JVM has thrown OutOfMemoryError; give back what was taken and return.
    if (url_chars == NULL || method_chars == NULL || (body != NULL && body_bytes == NULL)) goto release;
    if (!cyl_string_list(env, headers, &header_list)) goto release;

    curl_easy_setopt(curl, CURLOPT_URL, url_chars);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, header_list);
    cyl_set_options(curl, handle);
    cyl_set_login(curl, url_chars);
    cyl_set_method(curl, method_chars, body_bytes, body_size);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, cyl_append);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &received_body);
    cyl_header_sink sink = {&received_headers, curl};
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, cyl_header);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, &sink);
    CURLcode code = cyl_run(connection, handle, &received_headers, error, &keep);
    if (!atomic_load(&handle->canceled) &&
        cyl_upload_was_cut(curl, code, received_headers.size + received_body.size, body_bytes == NULL ? 0 : body_size)) {
        curl_easy_setopt(curl, CURLOPT_FRESH_CONNECT, 1L);
        error[0] = '\0';
        code = cyl_run(connection, handle, &received_headers, error, &keep);
    }
    if (code == CURLE_ABORTED_BY_CALLBACK && atomic_load(&handle->canceled)) {
        cyl_throw(env, "Canceled");
    } else if (received_body.failed || received_headers.failed) {
        cyl_throw(env, "out of memory, or a response of 2 GiB or more");
    } else if (code != CURLE_OK) {
        cyl_throw_curl(env, code, error);
    } else {
        result = cyl_response(env, curl, url_chars, &received_headers, &received_body);
    }

release:
    cyl_release(connection, keep);
    curl_slist_free_all(header_list);
    free(received_headers.data);
    free(received_body.data);
    if (url_chars != NULL) (*env)->ReleaseStringUTFChars(env, url, url_chars);
    if (method_chars != NULL) (*env)->ReleaseStringUTFChars(env, method, method_chars);
    if (body_bytes != NULL) (*env)->ReleaseByteArrayElements(env, body, body_bytes, JNI_ABORT);
    return result;
}
