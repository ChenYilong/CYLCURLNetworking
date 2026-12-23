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

static int cyl_progress(void *user, curl_off_t dltotal, curl_off_t dlnow, curl_off_t ultotal, curl_off_t ulnow) {
    (void) dltotal; (void) dlnow; (void) ultotal; (void) ulnow;
    return atomic_load(&((cyl_handle *) user)->canceled); // Non-zero aborts the transfer.
}

static void cyl_throw(JNIEnv *env, const char *message) {
    jclass type = (*env)->FindClass(env, "java/io/IOException");
    if (type != NULL) (*env)->ThrowNew(env, type, message);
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
// proxy match the new request. Only a handle that finished a request normally goes back.
// [CN] 空闲的 easy handle 保留已打开的连接。请求从池中取一个 handle（没有则新建），同一时刻只有一个线程拥有该 handle 及其连接缓存
// （libcurl 不支持多线程同时共享连接缓存）。libcurl 只会复用 CA、校验设置、域名映射与代理都一致的连接；只有正常完成请求的 handle 才放回池中。
#define CYL_POOL_MAX 8
// A handle idle this long is closed (the age after which curl itself no longer reuses a connection).
#define CYL_POOL_IDLE_SECONDS 118
static struct {
    CURL *curl;
    time_t released;
} cyl_pool[CYL_POOL_MAX];
static int cyl_pool_size;
static pthread_mutex_t cyl_pool_lock = PTHREAD_MUTEX_INITIALIZER;

static time_t cyl_now(void) {
    struct timespec now = {0};
#ifdef CLOCK_BOOTTIME
    clock_gettime(CLOCK_BOOTTIME, &now); // Counts the time the device sleeps.
#else
    clock_gettime(CLOCK_MONOTONIC, &now); // curl-host.sh on a Mac.
#endif
    return now.tv_sec;
}

static CURL *cyl_acquire(void) {
    CURL *curl = NULL;
    CURL *expired[CYL_POOL_MAX];
    int expired_count = 0;
    const time_t now = cyl_now();
    pthread_mutex_lock(&cyl_pool_lock);
    int kept = 0;
    for (int i = 0; i < cyl_pool_size; i++) {
        if (now - cyl_pool[i].released > CYL_POOL_IDLE_SECONDS) expired[expired_count++] = cyl_pool[i].curl;
        else cyl_pool[kept++] = cyl_pool[i];
    }
    cyl_pool_size = kept;
    if (cyl_pool_size > 0) curl = cyl_pool[--cyl_pool_size].curl;
    pthread_mutex_unlock(&cyl_pool_lock);
    // Closing a connection can block, so outside the lock.
    for (int i = 0; i < expired_count; i++) curl_easy_cleanup(expired[i]);
    return curl != NULL ? curl : curl_easy_init();
}

static void cyl_release(CURL *curl, int reusable) {
    if (reusable) {
        curl_easy_reset(curl); // clears the options, keeps the open connections
        pthread_mutex_lock(&cyl_pool_lock);
        if (cyl_pool_size < CYL_POOL_MAX) {
            cyl_pool[cyl_pool_size].curl = curl;
            cyl_pool[cyl_pool_size++].released = cyl_now();
            curl = NULL;
        }
        pthread_mutex_unlock(&cyl_pool_lock);
    }
    if (curl != NULL) curl_easy_cleanup(curl);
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
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_setReadTimeout(JNIEnv *env, jclass type, jlong handle, jlong millis) {
    (void) env; (void) type;
    ((cyl_handle *) (intptr_t) handle)->read_timeout_ms = (long) millis;
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_cancel(JNIEnv *env, jclass type, jlong handle) {
    (void) env; (void) type;
    atomic_store(&((cyl_handle *) (intptr_t) handle)->canceled, 1);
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
    // Read timeout: fewer than 1 byte a second for this long ends the transfer. curl counts whole seconds, so round up.
    if (handle->read_timeout_ms > 0) {
        curl_easy_setopt(curl, CURLOPT_LOW_SPEED_LIMIT, 1L);
        curl_easy_setopt(curl, CURLOPT_LOW_SPEED_TIME, (handle->read_timeout_ms - 1) / 1000 + 1);
    }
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
    if (!cyl_set(env, result, 1, (*env)->NewStringUTF(env, final_url != NULL ? final_url : url))) return NULL;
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
    CURL *curl = cyl_acquire();
    if (curl == NULL) {
        cyl_throw(env, "curl_easy_init failed");
        return NULL;
    }
    curl_easy_setopt(curl, CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2); // NOSONAR TLS 1.2 is the minimum; known c:S4423 false positive.
    char error[CURL_ERROR_SIZE] = {0};
    cyl_buffer received_headers = {0};
    cyl_buffer received_body = {0};
    jobjectArray result = NULL;

    const char *url_chars = (*env)->GetStringUTFChars(env, url, NULL);
    const char *method_chars = (*env)->GetStringUTFChars(env, method, NULL);
    jbyte *body_bytes = body != NULL ? (*env)->GetByteArrayElements(env, body, NULL) : NULL;
    jsize body_size = body != NULL ? (*env)->GetArrayLength(env, body) : 0;
    struct curl_slist *header_list = NULL;
    // After an allocation failure the JVM has thrown OutOfMemoryError; give back what was taken and return.
    if (url_chars == NULL || method_chars == NULL || (body != NULL && body_bytes == NULL)) goto release;
    if (!cyl_string_list(env, headers, &header_list)) goto release;

    curl_easy_setopt(curl, CURLOPT_URL, url_chars);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, header_list);
    cyl_set_options(curl, handle);
    cyl_set_method(curl, method_chars, body_bytes, body_size);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, cyl_append);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &received_body);
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, cyl_append);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, &received_headers);
    curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, cyl_progress);
    curl_easy_setopt(curl, CURLOPT_XFERINFODATA, handle);

    CURLcode code = curl_easy_perform(curl);
    if (code == CURLE_ABORTED_BY_CALLBACK && atomic_load(&handle->canceled)) {
        cyl_throw(env, "Canceled");
    } else if (code != CURLE_OK) {
        cyl_throw_curl(env, code, error);
    } else if (received_body.failed || received_headers.failed) {
        cyl_throw(env, "out of memory");
    } else {
        result = cyl_response(env, curl, url_chars, &received_headers, &received_body);
    }

release:
    cyl_release(curl, result != NULL);
    curl_slist_free_all(header_list);
    free(received_headers.data);
    free(received_body.data);
    if (url_chars != NULL) (*env)->ReleaseStringUTFChars(env, url, url_chars);
    if (method_chars != NULL) (*env)->ReleaseStringUTFChars(env, method, method_chars);
    if (body_bytes != NULL) (*env)->ReleaseByteArrayElements(env, body, body_bytes, JNI_ABORT);
    return result;
}
