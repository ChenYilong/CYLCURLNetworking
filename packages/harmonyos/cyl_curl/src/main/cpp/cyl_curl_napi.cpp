// [EN] Node-API bridge from CylCurlEngine (ArkTS) to libcurl: one easy handle per request, run on a worker thread.
// [CN] CylCurlEngine 到 libcurl 的 Node-API 桥：每个请求一个 easy handle，在工作线程上执行。
// Only Node-API calls are used, so scripts/verify-harmonyos/host-check.sh can build this file against Node.js.
#include "napi/native_api.h"

#include <curl/curl.h>

#include "cyl_resend.h"

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <deque>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>
#include <pthread.h>
#include <strings.h>

namespace {

// Used when the caller passes no CA certificates. A request with it succeeded on an x86_64 emulator (2026-12-24).
const char *const kSystemCaFile = "/etc/ssl/certs/cacert.pem";

struct Task {
    std::atomic<bool> canceled{false};
    std::mutex wake_mutex;
    CURLM *multi = nullptr; // The multi handle of the running transfer, for cancel to wake; guarded by wake_mutex.
};

// The transfers between create() and their completion, by id; used from the JS thread.
class TaskRegistry {
public:
    int64_t Add() {
        std::scoped_lock lock(mutex_);
        const int64_t id = next_id_++;
        tasks_[id] = std::make_shared<Task>();
        return id;
    }

    // nullptr for an unknown id.
    std::shared_ptr<Task> Find(int64_t id) {
        std::scoped_lock lock(mutex_);
        auto found = tasks_.find(id);
        return found == tasks_.end() ? nullptr : found->second;
    }

    void Forget(int64_t id) {
        std::scoped_lock lock(mutex_);
        tasks_.erase(id);
    }

private:
    std::mutex mutex_;
    std::unordered_map<int64_t, std::shared_ptr<Task>> tasks_;
    int64_t next_id_ = 1;
};

TaskRegistry &Tasks() {
    static TaskRegistry tasks;
    return tasks;
}

// Input, copied on the JS thread.
struct Request {
    std::string url;
    std::string method;
    std::string body;
    bool has_body = false;
    std::string ca_pem;
    bool has_ca = false;
    std::vector<std::string> headers;
    std::vector<std::string> connect_to;
    long connect_timeout_ms = 0;
    long read_timeout_ms = 0; // 0: no limit.
    bool follow_redirects = false;
    bool http3 = false;
};

// Output, written by the worker thread.
struct Response {
    bool ok = false;
    std::string error;
    long status = 0;
    long http_version = 0;
    std::string final_url;
    std::string headers;
    std::string body;
};

struct Call {
    int64_t id = 0;
    std::shared_ptr<Task> task;
    Request request;
    Response response;
    // JS side.
    napi_threadsafe_function done = nullptr; // Takes the finished call back to the JS thread.
    napi_deferred deferred = nullptr;
};

size_t Append(char *chunk, size_t size, size_t count, void *user) {
    auto *target = static_cast<std::string *>(user);
    // An ArrayBuffer and a string take an int32 length; a larger one would be cut or not made, without an error.
    if (size * count > static_cast<size_t>(INT32_MAX) - target->size()) return 0;
    try {
        target->append(chunk, size * count);
    } catch (const std::bad_alloc &) {
        return 0; // curl stops with CURLE_WRITE_ERROR.
    }
    return size * count;
}

// Idle easy handles with the multi handle that ran them, which owns their open connections and resolver threads. The
// same pool and limits as cyl_curl_jni.c: at most 8 pairs, one idle for more than 118 s is closed, 5 connections each.
struct Connection {
    CURLM *multi = nullptr;
    CURL *easy = nullptr;
    time_t released = 0;
};

constexpr size_t kPoolMax = 8;
constexpr time_t kPoolIdleSeconds = 118;
constexpr long kMaxConnects = 5;
[[maybe_unused]] constexpr long kResolveThreads = 64; // as CYL_RESOLVE_THREADS in cyl_curl_jni.c

time_t Uptime() {
    struct timespec now = {0, 0};
#ifdef CLOCK_BOOTTIME
    clock_gettime(CLOCK_BOOTTIME, &now); // Counts the time the device sleeps.
#else
    clock_gettime(CLOCK_MONOTONIC, &now); // host-check.sh on a Mac.
#endif
    return now.tv_sec;
}

void Close(const Connection &connection) {
    if (connection.easy != nullptr) curl_easy_cleanup(connection.easy);
    if (connection.multi != nullptr) curl_multi_cleanup(connection.multi);
}

// Puts the percent-decoded part into *out, which stays null when the URL has none. False when it cannot be passed on: an
// option is a C string, so a NUL cannot. CURLU_URLDECODE would refuse every control character.
bool UrlPart(CURL *curl, const CURLU *url, CURLUPart part, CURLUcode none, char **out) {
    char *raw = nullptr;
    const CURLUcode code = curl_url_get(url, part, &raw, 0);
    if (code != CURLUE_OK) return code == none;
    int length = 0;
    *out = curl_easy_unescape(curl, raw, 0, &length);
    curl_free(raw);
    return *out != nullptr && std::char_traits<char>::length(*out) == static_cast<size_t>(length);
}

// libcurl 8.24.0 takes the login of each hop from that hop's URL, so an absolute Location to the same origin would lose it.
// Given as options it goes on to the same origin, and only there. A login with %00 is left to the URL.
void SetLogin(const Connection &connection, const std::string &url) {
    const std::unique_ptr<CURLU, decltype(&curl_url_cleanup)> parts(curl_url(), &curl_url_cleanup);
    if (parts == nullptr || curl_url_set(parts.get(), CURLUPART_URL, url.c_str(), 0) != CURLUE_OK) return;
    char *user = nullptr;
    char *password = nullptr;
    if (UrlPart(connection.easy, parts.get(), CURLUPART_USER, CURLUE_NO_USER, &user) &&
        UrlPart(connection.easy, parts.get(), CURLUPART_PASSWORD, CURLUE_NO_PASSWORD, &password) &&
        (user != nullptr || password != nullptr)) {
        curl_easy_setopt(connection.easy, CURLOPT_USERNAME, user != nullptr ? user : "");
        curl_easy_setopt(connection.easy, CURLOPT_PASSWORD, password != nullptr ? password : "");
    }
    curl_free(user);
    curl_free(password);
}

struct HeaderSink {
    std::string *headers;
    CURL *curl;
};

// Whether a Location line names a login of its own.
bool LocationHasLogin(std::string_view line) {
    constexpr std::string_view kName = "location:";
    if (line.size() <= kName.size() || strncasecmp(line.data(), kName.data(), kName.size()) != 0) return false;
    line.remove_prefix(kName.size());
    line.remove_prefix(std::min(line.find_first_not_of(" \t"), line.size()));
    const size_t scheme = line.find_first_of(":/?#");
    const bool has_scheme = scheme != std::string_view::npos && line[scheme] == ':';
    if (has_scheme) line.remove_prefix(scheme + 1);
    // libcurl reads an authority after one to three slashes; without a scheme a single slash starts a path.
    const size_t slashes = std::min(line.find_first_not_of('/'), line.size());
    if (slashes < (has_scheme ? 1U : 2U) || slashes > 3) return false;
    line.remove_prefix(slashes);
    const size_t end = line.find_first_of("@/?#\r\n"); // '@' first: the authority names a login.
    return end != std::string_view::npos && line[end] == '@';
}

// Collects the header lines. A Location with a login of its own takes the options away, which would win over it.
size_t Header(char *chunk, size_t size, size_t count, void *user) {
    const auto *sink = static_cast<const HeaderSink *>(user);
    if (LocationHasLogin(std::string_view(chunk, size * count))) {
        curl_easy_setopt(sink->curl, CURLOPT_USERNAME, nullptr);
        curl_easy_setopt(sink->curl, CURLOPT_PASSWORD, nullptr);
    }
    return Append(chunk, size, count, sink->headers);
}

// Gives the connection a handle when it has none; false when that fails. TLS 1.2 is set as the minimum before
// anyone else sees it, on pooled ones too: curl_easy_reset in Release clears it.
bool Easy(Connection &connection) {
    if (connection.easy == nullptr) connection.easy = curl_easy_init();
    if (connection.easy == nullptr) return false;
    curl_easy_setopt(connection.easy, CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2); // NOSONAR TLS 1.2 is the minimum; known c:S4423 false positive.
    return true;
}

class Pool {
public:
    // Both members are nullptr when a new pair could not be made.
    Connection Acquire() {
        Connection connection;
        std::vector<Connection> expired;
        {
            std::scoped_lock lock(mutex_);
            const time_t now = Uptime();
            std::vector<Connection> kept;
            for (const Connection &idle : idle_) {
                (now - idle.released > kPoolIdleSeconds ? expired : kept).push_back(idle);
            }
            if (!kept.empty()) {
                connection = kept.back();
                kept.pop_back();
            }
            idle_.swap(kept);
        }
        for (const Connection &old : expired) Close(old); // Closing can block, so outside the lock.
        if (!Easy(connection)) return Connection{}; // Only a new one can fail: there is no multi handle yet.
        if (connection.multi == nullptr) {
            connection.multi = curl_multi_init();
            if (connection.multi == nullptr) {
                Close(connection);
                return Connection{};
            }
            curl_multi_setopt(connection.multi, CURLMOPT_MAXCONNECTS, kMaxConnects);
#if LIBCURL_VERSION_NUM >= 0x081400 // 8.20.0
            // Without it curl_multi_cleanup waits for a hanging DNS lookup, which holds up cancel and the timeouts.
            curl_multi_setopt(connection.multi, CURLMOPT_QUICK_EXIT, 1L);
            curl_multi_setopt(connection.multi, CURLMOPT_RESOLVE_THREADS_MAX, kResolveThreads);
#endif
        }
        return connection;
    }

    void Release(Connection connection, bool keep) {
        if (keep) {
            curl_easy_reset(connection.easy); // clears the options; the multi handle keeps the open connections
            connection.released = Uptime();
            std::scoped_lock lock(mutex_);
            if (idle_.size() < kPoolMax) {
                idle_.push_back(connection);
                return;
            }
        }
        Close(connection);
    }

private:
    std::mutex mutex_;
    std::vector<Connection> idle_;
};

Pool &Connections() {
    static Pool pool;
    return pool;
}

// False when a line cannot be added: a shorter list would silently drop headers or host mappings.
bool AppendAll(const std::vector<std::string> &lines, struct curl_slist **list) {
    for (const std::string &line : lines) {
        struct curl_slist *next = curl_slist_append(*list, line.c_str());
        if (next == nullptr) return false;
        *list = next;
    }
    return true;
}

// The read timeout of one transfer. It runs from the moment a connection is ready for the request (also after a
// redirect) and restarts with every byte sent or received; before that the connect timeout applies.
struct ReadClock {
    CURL *curl = nullptr;
    bool connected = false;
    long redirects = 0; // CURLINFO_REDIRECT_COUNT when the connection became ready.
    long resolved = -1; // CURLINFO_REDIRECT_COUNT when the last lookup was over; -1 while one may be running.
    curl_off_t bytes = 0;
    std::chrono::steady_clock::time_point last_byte;
};

// A name is about to be looked up (also to replace a dead connection): the read timeout stops.
int ResolverStarts(void *, void *, void *user) {
    auto *clock = static_cast<ReadClock *>(user);
    clock->connected = false;
    clock->resolved = -1;
    return 0;
}

// A new socket: curl connects again (a redirect, or a reused connection that was dead), so the read timeout stops
// until that connection is ready. It has an address, so the lookup is over.
int SocketOpened(void *user, curl_socket_t, curlsocktype) {
    auto *clock = static_cast<ReadClock *>(user);
    clock->connected = false;
    curl_easy_getinfo(clock->curl, CURLINFO_REDIRECT_COUNT, &clock->resolved);
    return CURL_SOCKOPT_OK;
}

int Connected(void *user, char *, char *, int, int) {
    auto *clock = static_cast<ReadClock *>(user);
    clock->connected = true;
    curl_easy_getinfo(clock->curl, CURLINFO_REDIRECT_COUNT, &clock->redirects);
    clock->resolved = clock->redirects;
    clock->last_byte = std::chrono::steady_clock::now();
    return CURL_PREREQFUNC_OK;
}

// Milliseconds left before the read timeout, or 1000 while it is not running.
long ReadTimeLeft(ReadClock *clock, std::string_view headers, long timeout_ms) {
    long redirects = 0;
    curl_easy_getinfo(clock->curl, CURLINFO_REDIRECT_COUNT, &redirects);
    if (timeout_ms <= 0 || !clock->connected || redirects != clock->redirects) return 1000;
    curl_off_t received = 0;
    curl_off_t sent = 0;
    curl_easy_getinfo(clock->curl, CURLINFO_SIZE_DOWNLOAD_T, &received);
    curl_easy_getinfo(clock->curl, CURLINFO_SIZE_UPLOAD_T, &sent);
    const curl_off_t bytes = received + sent + static_cast<curl_off_t>(headers.size());
    const auto now = std::chrono::steady_clock::now();
    if (bytes != clock->bytes) {
        clock->bytes = bytes;
        clock->last_byte = now;
    }
    const auto idle = std::chrono::duration_cast<std::chrono::milliseconds>(now - clock->last_byte).count();
    return timeout_ms - static_cast<long>(idle);
}

// Whether the pair may go back to the pool (the rule of cyl_keeps in cyl_curl_jni.c): a kept multi handle is never
// joined by cancel and leaves no thread behind for every failed call; it is closed only when a lookup may still be
// running.
bool Keeps(const ReadClock &clock, CURLcode result) {
    long redirects = 0;
    curl_easy_getinfo(clock.curl, CURLINFO_REDIRECT_COUNT, &redirects);
    return result == CURLE_OK || result == CURLE_COULDNT_RESOLVE_HOST || clock.resolved == redirects;
}

// curl_easy_perform would not do: libcurl calls the progress callback only once the connection is up, so cancel could
// not stop DNS, connect or the TLS handshake. This loop looks at the flag on every turn and cancel wakes the poll.
CURLcode Run(const Connection &connection, Task *task, long read_timeout_ms, const std::string &headers, char *error,
             bool *keep) {
    CURLM *const multi = connection.multi;
    CURL *const curl = connection.easy;
    if (task->canceled.load()) return CURLE_ABORTED_BY_CALLBACK;
    ReadClock clock;
    clock.curl = curl;
    curl_easy_setopt(curl, CURLOPT_RESOLVER_START_FUNCTION, ResolverStarts);
    curl_easy_setopt(curl, CURLOPT_RESOLVER_START_DATA, &clock);
    curl_easy_setopt(curl, CURLOPT_PREREQFUNCTION, Connected);
    curl_easy_setopt(curl, CURLOPT_PREREQDATA, &clock);
    curl_easy_setopt(curl, CURLOPT_SOCKOPTFUNCTION, SocketOpened);
    curl_easy_setopt(curl, CURLOPT_SOCKOPTDATA, &clock);
    if (curl_multi_add_handle(multi, curl) != CURLM_OK) return CURLE_FAILED_INIT;
    {
        std::scoped_lock lock(task->wake_mutex);
        task->multi = multi;
    }
    CURLcode result = CURLE_OK;
    int running = 1;
    while (running != 0 && result == CURLE_OK) {
        if (task->canceled.load()) {
            result = CURLE_ABORTED_BY_CALLBACK;
        } else if (curl_multi_perform(multi, &running) != CURLM_OK) {
            result = CURLE_RECV_ERROR;
        } else if (running != 0) {
            const long left = ReadTimeLeft(&clock, headers, read_timeout_ms);
            if (left <= 0) {
                std::snprintf(error, CURL_ERROR_SIZE, "read timeout: no data for %ld ms", read_timeout_ms);
                result = CURLE_OPERATION_TIMEDOUT;
            } else if (curl_multi_poll(multi, nullptr, 0, static_cast<int>(left < 1000 ? left : 1000), nullptr) != CURLM_OK) {
                result = CURLE_RECV_ERROR;
            }
        }
    }
    if (running == 0) {
        int queued = 0;
        while (const CURLMsg *message = curl_multi_info_read(multi, &queued)) {
            if (message->msg == CURLMSG_DONE) result = message->data.result;
        }
    }
    {
        std::scoped_lock lock(task->wake_mutex);
        task->multi = nullptr;
    }
    *keep = Keeps(clock, result);
    curl_multi_remove_handle(multi, curl);
#ifdef CURLMNWC_CLEAR_ALL // Older headers (host-check.sh can build against them) do not have it.
    // After a failure the connections and the DNS cache may be bad (the reason in cyl_curl_jni.c).
    if (result != CURLE_OK) curl_multi_setopt(multi, CURLMOPT_NETWORK_CHANGED, CURLMNWC_CLEAR_ALL);
#endif
    return result;
}

// Whether the transfer that just ended is an upload to send once more (cyl_resend.h).
bool UploadWasCut(CURL *curl, CURLcode code, size_t answered, size_t body_size, bool canceled) {
    long new_connections = 0;
    long redirects = 0;
    curl_off_t sent = 0;
    return curl_easy_getinfo(curl, CURLINFO_NUM_CONNECTS, &new_connections) == CURLE_OK &&
           curl_easy_getinfo(curl, CURLINFO_REDIRECT_COUNT, &redirects) == CURLE_OK &&
           curl_easy_getinfo(curl, CURLINFO_SIZE_UPLOAD_T, &sent) == CURLE_OK &&
           cyl_may_send_again(code == CURLE_SEND_ERROR, new_connections, redirects, static_cast<long long>(answered), sent,
                              static_cast<long long>(body_size), canceled);
}

// Runs the transfer, and once more for an upload that was cut (cyl_resend.h).
CURLcode Transfer(const Connection &connection, const Call *call, char *error, bool *keep) {
    const Request &request = call->request;
    const Response &response = call->response;
    CURLcode code = Run(connection, call->task.get(), request.read_timeout_ms, response.headers, error, keep);
    if (UploadWasCut(connection.easy, code, response.headers.size() + response.body.size(),
                     request.has_body ? request.body.size() : 0, call->task->canceled.load())) {
        curl_easy_setopt(connection.easy, CURLOPT_FRESH_CONNECT, 1L);
        *error = '\0';
        code = Run(connection, call->task.get(), request.read_timeout_ms, response.headers, error, keep);
    }
    return code;
}

void Perform(Call *call) {
    const Request &request = call->request;
    Response &response = call->response;
    if (call->task->canceled.load()) {
        response.error = "Canceled";
        return;
    }
    const Connection connection = Connections().Acquire();
    CURL *curl = connection.easy;
    if (curl == nullptr) {
        response.error = "curl init failed";
        return;
    }
    std::array<char, CURL_ERROR_SIZE> error{};
    struct curl_slist *header_list = nullptr;
    struct curl_slist *connect_to_list = nullptr;
    if (!AppendAll(request.headers, &header_list) || !AppendAll(request.connect_to, &connect_to_list)) {
        response.error = "out of memory";
        Connections().Release(connection, true); // Nothing ran on it.
        curl_slist_free_all(header_list);
        curl_slist_free_all(connect_to_list);
        return;
    }

    curl_easy_setopt(curl, CURLOPT_URL, request.url.c_str());
    SetLogin(connection, request.url);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error.data());
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, header_list);
    // HTTPDNS: connect to the mapped address on any port, also after a redirect; Host, SNI and the certificate keep the name.
    if (connect_to_list != nullptr) curl_easy_setopt(curl, CURLOPT_CONNECT_TO, connect_to_list);
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, ""); // Every encoding libcurl can decode; the body is decoded.
    curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, static_cast<long>(CURL_HTTP_VERSION_2TLS));
    // HTTP/3 with curl's own fallback to HTTP/2 or 1.1; a libcurl built without HTTP/3 refuses the option, and HTTP/2 stays.
    if (request.http3) curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, static_cast<long>(CURL_HTTP_VERSION_3));
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
    if (request.follow_redirects) {
        // CURLFOLLOW_OBEYCODE (2), not FIRSTONLY (3): a 307 or 308 keeps the method (also a custom one such as PUT or DELETE), a 303
        // becomes GET. Older libcurl (before 8.13) reads any non-zero value as "follow".
        curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 2L);
        curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 20L);     // The same limit as OkHttp.
    }
    if (request.connect_timeout_ms > 0) curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, request.connect_timeout_ms);
    if (request.has_ca) {
        struct curl_blob blob;
        blob.data = call->request.ca_pem.data(); // curl copies it (CURL_BLOB_COPY).
        blob.len = request.ca_pem.size();
        blob.flags = CURL_BLOB_COPY;
        curl_easy_setopt(curl, CURLOPT_CAINFO_BLOB, &blob);
    } else {
        curl_easy_setopt(curl, CURLOPT_CAINFO, kSystemCaFile);
    }

    if (request.method == "HEAD") {
        curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
    } else if (request.method != "GET") {
        if (request.has_body) {
            curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, static_cast<curl_off_t>(request.body.size()));
            curl_easy_setopt(curl, CURLOPT_POSTFIELDS, request.body.data());
        }
        if (request.method != "POST") curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, request.method.c_str());
    }

    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, Append);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &response.body);
    HeaderSink sink{&response.headers, curl};
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, Header);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, &sink);

    bool keep = true;
    if (const CURLcode code = Transfer(connection, call, error.data(), &keep);
        code == CURLE_ABORTED_BY_CALLBACK && call->task->canceled.load()) {
        response.error = "Canceled";
    } else if (code != CURLE_OK) {
        response.error = "curl error " + std::to_string(static_cast<int>(code)) + ": " +
                         (error.front() != '\0' ? error.data() : curl_easy_strerror(code));
    } else {
        char *final_url = nullptr;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &response.status);
        curl_easy_getinfo(curl, CURLINFO_HTTP_VERSION, &response.http_version);
        curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &final_url);
        response.final_url = final_url != nullptr ? final_url : request.url;
        response.ok = true;
    }
    // The handle still points into this frame and the two lists until it is reset or closed, and it runs nothing before.
    Connections().Release(connection, keep);
    curl_slist_free_all(header_list);
    curl_slist_free_all(connect_to_list);
}

bool ReadString(napi_env env, napi_value value, std::string *out) {
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return false;
    std::string text(length, '\0');
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, value, &text[0], length + 1, &copied) != napi_ok) return false;
    text.resize(copied);
    // curl reads C strings: what follows a NUL would be dropped without a word.
    if (std::char_traits<char>::length(text.c_str()) != text.size()) return false;
    *out = text;
    return true;
}

// The property, or nullptr when it is missing or undefined.
napi_value Property(napi_env env, napi_value object, const char *name) {
    napi_value value = nullptr;
    napi_valuetype type = napi_undefined;
    if (napi_get_named_property(env, object, name, &value) != napi_ok) return nullptr;
    if (napi_typeof(env, value, &type) != napi_ok || type == napi_undefined || type == napi_null) return nullptr;
    return value;
}

bool ReadStringArray(napi_env env, napi_value array, std::vector<std::string> *out) {
    uint32_t length = 0;
    if (napi_get_array_length(env, array, &length) != napi_ok) return false;
    for (uint32_t i = 0; i < length; i++) {
        napi_value element = nullptr;
        std::string text;
        if (napi_get_element(env, array, i, &element) != napi_ok || !ReadString(env, element, &text)) return false;
        out->push_back(text);
    }
    return true;
}

bool ReadRequest(napi_env env, napi_value args, Request *request) {
    napi_value value = Property(env, args, "url");
    if (value == nullptr || !ReadString(env, value, &request->url)) return false;
    value = Property(env, args, "method");
    if (value == nullptr || !ReadString(env, value, &request->method)) return false;
    value = Property(env, args, "headers");
    if (value != nullptr && !ReadStringArray(env, value, &request->headers)) return false;
    value = Property(env, args, "connectTo");
    if (value != nullptr && !ReadStringArray(env, value, &request->connect_to)) return false;
    value = Property(env, args, "body");
    if (value != nullptr) {
        void *data = nullptr;
        size_t length = 0;
        if (napi_get_arraybuffer_info(env, value, &data, &length) != napi_ok) return false;
        request->body.assign(static_cast<const char *>(data), length);
        request->has_body = true;
    }
    value = Property(env, args, "caPem");
    if (value != nullptr) {
        if (!ReadString(env, value, &request->ca_pem)) return false;
        request->has_ca = true;
    }
    value = Property(env, args, "connectTimeoutMs");
    if (value != nullptr) {
        int64_t millis = 0;
        if (napi_get_value_int64(env, value, &millis) != napi_ok) return false;
        request->connect_timeout_ms = static_cast<long>(millis);
    }
    value = Property(env, args, "readTimeoutMs");
    if (value != nullptr) {
        int64_t millis = 0;
        if (napi_get_value_int64(env, value, &millis) != napi_ok) return false;
        request->read_timeout_ms = static_cast<long>(millis);
    }
    value = Property(env, args, "followRedirects");
    if (value != nullptr && napi_get_value_bool(env, value, &request->follow_redirects) != napi_ok) return false;
    value = Property(env, args, "http3");
    if (value != nullptr && napi_get_value_bool(env, value, &request->http3) != napi_ok) return false;
    return true;
}

// An exception that left a Node-API callback would end the app.
void Execute(Call *call) {
    try {
        Perform(call);
    } catch (const std::bad_alloc &) {
        call->response.ok = false;
        call->response.error = "out of memory"; // short enough to need no allocation
    }
}

// Takes a finished call back to the JS thread, which frees it.
void Deliver(Call *call) {
    std::unique_ptr<Call> owner(call);
    const napi_threadsafe_function done = call->done; // The JS thread may free the call as soon as it has it.
    const int64_t id = call->id;
    const napi_status status = napi_call_threadsafe_function(done, call, napi_tsfn_blocking);
    if (status == napi_ok) {
        static_cast<void>(owner.release());
    } else {
        Tasks().Forget(id); // The environment is going away: nobody waits for the answer.
    }
    if (status != napi_closing) napi_release_threadsafe_function(done, napi_tsfn_release);
}

// The transfers that run at once, as OkHttp's dispatcher limits them; the others wait in order, without a thread.
constexpr size_t kMaxRunning = 64;
// A thread of its own for each running transfer, not the runtime's async-work pool: a few slow requests would hold all
// of its threads and delay the async work of every other module of the app.
constexpr size_t kThreadStack = 1024 * 1024;

void *Work(void *first);

class Dispatcher {
public:
    // False when no thread could be started; the call is then still the caller's.
    bool Start(Call *call) {
        std::scoped_lock lock(mutex_);
        if (running_ >= kMaxRunning) {
            waiting_.push_back(call);
            return true;
        }
        pthread_attr_t attributes;
        if (pthread_attr_init(&attributes) != 0) return false;
        pthread_attr_setstacksize(&attributes, kThreadStack);
        pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
        pthread_t thread;
        const bool started = pthread_create(&thread, &attributes, Work, call) == 0;
        pthread_attr_destroy(&attributes);
        if (started) running_++;
        return started;
    }

    // The call a thread runs after the one it finished, or nullptr when the thread is to end.
    Call *Next() {
        std::scoped_lock lock(mutex_);
        if (waiting_.empty()) {
            running_--;
            return nullptr;
        }
        Call *call = waiting_.front();
        waiting_.pop_front();
        return call;
    }

    // The waiting call with this id, taken out of the queue, or nullptr.
    Call *Take(int64_t id) {
        std::scoped_lock lock(mutex_);
        for (auto call = waiting_.begin(); call != waiting_.end(); ++call) {
            if ((*call)->id == id) {
                Call *found = *call;
                waiting_.erase(call);
                return found;
            }
        }
        return nullptr;
    }

private:
    std::mutex mutex_;
    std::deque<Call *> waiting_;
    size_t running_ = 0;
};

Dispatcher &Calls() {
    static Dispatcher calls;
    return calls;
}

void *Work(void *first) {
    for (auto *call = static_cast<Call *>(first); call != nullptr; call = Calls().Next()) {
        Execute(call);
        Deliver(call);
    }
    return nullptr;
}

void Reject(napi_env env, napi_deferred deferred, const char *text) {
    napi_value message = nullptr;
    napi_value error = nullptr;
    napi_create_string_utf8(env, text, NAPI_AUTO_LENGTH, &message);
    napi_create_error(env, nullptr, message, &error);
    napi_reject_deferred(env, deferred, error);
}

void Complete(napi_env env, napi_value, void *, void *data) {
    std::unique_ptr<Call> call(static_cast<Call *>(data));
    Tasks().Forget(call->id);
    if (env == nullptr) return; // The environment is going away.
    const Response &response = call->response;
    void *buffer_data = nullptr;
    napi_value body = nullptr;
    if (!response.ok) {
        Reject(env, call->deferred, response.error.c_str());
    } else if (napi_create_arraybuffer(env, response.body.size(), &buffer_data, &body) != napi_ok ||
               (buffer_data == nullptr && !response.body.empty())) { // OpenHarmony can answer napi_ok without a buffer.
        napi_value pending = nullptr;
        napi_get_and_clear_last_exception(env, &pending);
        Reject(env, call->deferred, "out of memory");
    } else {
        napi_value result = nullptr;
        napi_value value = nullptr;
        napi_create_object(env, &result);
        napi_create_int64(env, response.status, &value);
        napi_set_named_property(env, result, "code", value);
        napi_create_string_utf8(env, response.final_url.c_str(), response.final_url.size(), &value);
        napi_set_named_property(env, result, "url", value);
        napi_create_string_latin1(env, response.headers.data(), response.headers.size(), &value);
        napi_set_named_property(env, result, "headers", value);
        if (buffer_data != nullptr && !response.body.empty()) {
            std::memcpy(buffer_data, response.body.data(), response.body.size());
        }
        napi_set_named_property(env, result, "body", body);
        napi_create_int64(env, response.http_version, &value);
        napi_set_named_property(env, result, "httpVersion", value);
        napi_resolve_deferred(env, call->deferred, result);
    }
}

napi_value Create(napi_env env, napi_callback_info) {
    napi_value result = nullptr;
    napi_create_int64(env, Tasks().Add(), &result);
    return result;
}

napi_value PerformAsync(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    std::array<napi_value, 2> argv{};
    napi_get_cb_info(env, info, &argc, argv.data(), nullptr, nullptr);
    int64_t id = 0;
    bool have_id = argc >= 1 && napi_get_value_int64(env, argv[0], &id) == napi_ok;
    std::unique_ptr<Call> call;
    bool read = false;
    try {
        call = std::make_unique<Call>();
        read = have_id && argc >= 2 && ReadRequest(env, argv[1], &call->request);
    } catch (const std::bad_alloc &) {
        if (have_id) Tasks().Forget(id);
        napi_throw_error(env, nullptr, "out of memory");
        return nullptr;
    }
    if (!read) {
        if (have_id) Tasks().Forget(id); // create() registered it; nothing will run for it now
        napi_throw_type_error(env, nullptr, "perform(id, args): invalid arguments");
        return nullptr;
    }
    call->task = Tasks().Find(id);
    if (call->task == nullptr) {
        napi_throw_error(env, nullptr, "perform: unknown task id");
        return nullptr;
    }
    call->id = id;
    napi_value promise = nullptr;
    napi_value name = nullptr;
    if (napi_create_promise(env, &call->deferred, &promise) != napi_ok ||
        napi_create_string_utf8(env, "cylcurl.perform", NAPI_AUTO_LENGTH, &name) != napi_ok ||
        napi_create_threadsafe_function(env, nullptr, nullptr, name, 0, 1, nullptr, nullptr, nullptr, Complete,
                                        &call->done) != napi_ok) {
        Tasks().Forget(id);
        napi_throw_error(env, nullptr, "perform: could not start the transfer");
        return nullptr;
    }
    bool started = false;
    try {
        started = Calls().Start(call.get());
    } catch (const std::bad_alloc &) {
        started = false; // No room in the queue.
    }
    if (!started) {
        napi_release_threadsafe_function(call->done, napi_tsfn_release);
        Tasks().Forget(id);
        napi_throw_error(env, nullptr, "perform: could not start the transfer");
        return nullptr;
    }
    call.release(); // Complete owns it now
    return promise;
}

napi_value Cancel(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    std::array<napi_value, 1> argv{};
    napi_get_cb_info(env, info, &argc, argv.data(), nullptr, nullptr);
    int64_t id = 0;
    if (argc < 1 || napi_get_value_int64(env, argv[0], &id) != napi_ok) return nullptr;
    auto task = Tasks().Find(id); // An unknown id is a no-op.
    if (task != nullptr && !task->canceled.exchange(true)) {
        {
            std::scoped_lock lock(task->wake_mutex);
            if (task->multi != nullptr) curl_multi_wakeup(task->multi);
        }
        if (Call *waiting = Calls().Take(id); waiting != nullptr) { // It has no thread yet: end it at once.
            waiting->response.error = "Canceled";
            Deliver(waiting);
        }
    }
    return nullptr;
}

napi_value Version(napi_env env, napi_callback_info) {
    napi_value result = nullptr;
    napi_create_string_utf8(env, curl_version(), NAPI_AUTO_LENGTH, &result);
    return result;
}

napi_value Init(napi_env env, napi_value exports) {
    curl_global_init(CURL_GLOBAL_DEFAULT);
    std::array<napi_property_descriptor, 4> properties{{
        {"create", nullptr, Create, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"perform", nullptr, PerformAsync, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"cancel", nullptr, Cancel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"version", nullptr, Version, nullptr, nullptr, nullptr, napi_default, nullptr},
    }};
    napi_define_properties(env, exports, properties.size(), properties.data());
    return exports;
}

napi_module g_module = {1, 0, nullptr, Init, "cylcurlnapi", nullptr, {nullptr}};

} // namespace

extern "C" __attribute__((constructor)) void RegisterCylCurlNapiModule(void) {
    napi_module_register(&g_module);
}
