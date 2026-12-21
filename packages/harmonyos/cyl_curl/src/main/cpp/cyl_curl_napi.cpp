// Unverified: written without DevEco Studio (2026-12-18).
// [EN] Node-API bridge from CylCurlEngine (ArkTS) to libcurl: one easy handle per request, run on a worker thread.
// [CN] CylCurlEngine 到 libcurl 的 Node-API 桥：每个请求一个 easy handle，在工作线程上执行。
// Only Node-API calls are used, so scripts/verify-harmonyos/host-check.sh can build this file against Node.js.
#include "napi/native_api.h"

#include <curl/curl.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <new>
#include <string>
#include <unordered_map>
#include <vector>

namespace {

// Used when the caller passes no CA certificates. The path is unverified on HarmonyOS.
const char *const kSystemCaFile = "/etc/ssl/certs/cacert.pem";

struct Task {
    std::atomic<bool> canceled{false};
};

std::mutex g_tasks_mutex;
std::unordered_map<int64_t, std::shared_ptr<Task>> g_tasks;
int64_t g_next_id = 1;

struct Call {
    int64_t id = 0;
    std::shared_ptr<Task> task;
    // Input, copied on the JS thread.
    std::string url;
    std::string method;
    std::string body;
    bool has_body = false;
    std::string ca_pem;
    bool has_ca = false;
    std::vector<std::string> headers;
    std::vector<std::string> connect_to;
    long connect_timeout_ms = 0;
    bool follow_redirects = false;
    // Output, written by the worker thread.
    bool ok = false;
    std::string error;
    long status = 0;
    long http_version = 0;
    std::string final_url;
    std::string response_headers;
    std::string response_body;
    // JS side.
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
};

size_t Append(char *chunk, size_t size, size_t count, void *user) {
    auto *target = static_cast<std::string *>(user);
    try {
        target->append(chunk, size * count);
    } catch (const std::bad_alloc &) {
        return 0; // curl stops with CURLE_WRITE_ERROR.
    }
    return size * count;
}

int Progress(void *user, curl_off_t, curl_off_t, curl_off_t, curl_off_t) {
    return static_cast<Task *>(user)->canceled.load() ? 1 : 0; // Non-zero aborts the transfer.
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

void Perform(Call *call) {
    CURL *curl = curl_easy_init();
    if (curl == nullptr) {
        call->error = "curl_easy_init failed";
        return;
    }
    char error[CURL_ERROR_SIZE] = {0};
    struct curl_slist *header_list = nullptr;
    struct curl_slist *connect_to_list = nullptr;
    if (!AppendAll(call->headers, &header_list) || !AppendAll(call->connect_to, &connect_to_list)) {
        call->error = "out of memory";
        curl_easy_cleanup(curl);
        curl_slist_free_all(header_list);
        curl_slist_free_all(connect_to_list);
        return;
    }

    curl_easy_setopt(curl, CURLOPT_URL, call->url.c_str());
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, header_list);
    // HTTPDNS: connect to the mapped address on any port, also after a redirect; Host, SNI and the certificate keep the name.
    if (connect_to_list != nullptr) curl_easy_setopt(curl, CURLOPT_CONNECT_TO, connect_to_list);
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, ""); // Every encoding libcurl can decode; the body is decoded.
    curl_easy_setopt(curl, CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2); // NOSONAR TLS 1.2 is the minimum; known c:S4423 false positive.
    curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, static_cast<long>(CURL_HTTP_VERSION_2TLS));
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
    if (call->follow_redirects) {
        // CURLFOLLOW_OBEYCODE (2), not FIRSTONLY (3): a 307 or 308 keeps the method (also a custom one such as PUT or DELETE), a 303
        // becomes GET. Older libcurl (before 8.13) reads any non-zero value as "follow".
        curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 2L);
        curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 20L);     // The same limit as OkHttp.
    }
    if (call->connect_timeout_ms > 0) curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, call->connect_timeout_ms);
    if (call->has_ca) {
        struct curl_blob blob;
        blob.data = const_cast<char *>(call->ca_pem.data());
        blob.len = call->ca_pem.size();
        blob.flags = CURL_BLOB_COPY;
        curl_easy_setopt(curl, CURLOPT_CAINFO_BLOB, &blob);
    } else {
        curl_easy_setopt(curl, CURLOPT_CAINFO, kSystemCaFile);
    }

    if (call->method == "HEAD") {
        curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
    } else if (call->method != "GET") {
        if (call->has_body) {
            curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, static_cast<curl_off_t>(call->body.size()));
            curl_easy_setopt(curl, CURLOPT_POSTFIELDS, call->body.data());
        }
        if (call->method != "POST") curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, call->method.c_str());
    }

    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, Append);
    curl_easy_setopt(curl, CURLOPT_WRITEDATA, &call->response_body);
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, Append);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, &call->response_headers);
    curl_easy_setopt(curl, CURLOPT_NOPROGRESS, 0L);
    curl_easy_setopt(curl, CURLOPT_XFERINFOFUNCTION, Progress);
    curl_easy_setopt(curl, CURLOPT_XFERINFODATA, call->task.get());

    CURLcode code = curl_easy_perform(curl);
    if (code == CURLE_ABORTED_BY_CALLBACK && call->task->canceled.load()) {
        call->error = "Canceled";
    } else if (code != CURLE_OK) {
        char message[CURL_ERROR_SIZE + 64];
        std::snprintf(message, sizeof message, "curl error %d: %s", static_cast<int>(code),
                      error[0] != '\0' ? error : curl_easy_strerror(code));
        call->error = message;
    } else {
        char *final_url = nullptr;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &call->status);
        curl_easy_getinfo(curl, CURLINFO_HTTP_VERSION, &call->http_version);
        curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &final_url);
        call->final_url = final_url != nullptr ? final_url : call->url;
        call->ok = true;
    }
    curl_easy_cleanup(curl);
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

bool ReadCall(napi_env env, napi_value args, Call *call) {
    napi_value value = Property(env, args, "url");
    if (value == nullptr || !ReadString(env, value, &call->url)) return false;
    value = Property(env, args, "method");
    if (value == nullptr || !ReadString(env, value, &call->method)) return false;
    value = Property(env, args, "headers");
    if (value != nullptr && !ReadStringArray(env, value, &call->headers)) return false;
    value = Property(env, args, "connectTo");
    if (value != nullptr && !ReadStringArray(env, value, &call->connect_to)) return false;
    value = Property(env, args, "body");
    if (value != nullptr) {
        void *data = nullptr;
        size_t length = 0;
        if (napi_get_arraybuffer_info(env, value, &data, &length) != napi_ok) return false;
        call->body.assign(static_cast<const char *>(data), length);
        call->has_body = true;
    }
    value = Property(env, args, "caPem");
    if (value != nullptr) {
        if (!ReadString(env, value, &call->ca_pem)) return false;
        call->has_ca = true;
    }
    value = Property(env, args, "connectTimeoutMs");
    if (value != nullptr) {
        int64_t millis = 0;
        if (napi_get_value_int64(env, value, &millis) != napi_ok) return false;
        call->connect_timeout_ms = static_cast<long>(millis);
    }
    value = Property(env, args, "followRedirects");
    if (value != nullptr && napi_get_value_bool(env, value, &call->follow_redirects) != napi_ok) return false;
    return true;
}

void Execute(napi_env, void *data) {
    Perform(static_cast<Call *>(data));
}

void ForgetTask(int64_t id) {
    std::lock_guard<std::mutex> lock(g_tasks_mutex);
    g_tasks.erase(id);
}

void Complete(napi_env env, napi_status, void *data) {
    std::unique_ptr<Call> call(static_cast<Call *>(data));
    ForgetTask(call->id);
    if (!call->ok) {
        napi_value message = nullptr;
        napi_value error = nullptr;
        napi_create_string_utf8(env, call->error.c_str(), NAPI_AUTO_LENGTH, &message);
        napi_create_error(env, nullptr, message, &error);
        napi_reject_deferred(env, call->deferred, error);
    } else {
        napi_value result = nullptr;
        napi_value value = nullptr;
        napi_create_object(env, &result);
        napi_create_int64(env, call->status, &value);
        napi_set_named_property(env, result, "code", value);
        napi_create_string_utf8(env, call->final_url.c_str(), call->final_url.size(), &value);
        napi_set_named_property(env, result, "url", value);
        napi_create_string_latin1(env, call->response_headers.data(), call->response_headers.size(), &value);
        napi_set_named_property(env, result, "headers", value);
        void *buffer_data = nullptr;
        napi_create_arraybuffer(env, call->response_body.size(), &buffer_data, &value);
        if (buffer_data != nullptr && !call->response_body.empty()) {
            std::memcpy(buffer_data, call->response_body.data(), call->response_body.size());
        }
        napi_set_named_property(env, result, "body", value);
        napi_create_int64(env, call->http_version, &value);
        napi_set_named_property(env, result, "httpVersion", value);
        napi_resolve_deferred(env, call->deferred, result);
    }
    napi_delete_async_work(env, call->work);
}

napi_value Create(napi_env env, napi_callback_info) {
    auto task = std::make_shared<Task>();
    int64_t id = 0;
    {
        std::lock_guard<std::mutex> lock(g_tasks_mutex);
        id = g_next_id++;
        g_tasks[id] = task;
    }
    napi_value result = nullptr;
    napi_create_int64(env, id, &result);
    return result;
}

napi_value PerformAsync(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value argv[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    int64_t id = 0;
    auto call = std::make_unique<Call>();
    bool have_id = argc >= 1 && napi_get_value_int64(env, argv[0], &id) == napi_ok;
    if (!have_id || argc < 2 || !ReadCall(env, argv[1], call.get())) {
        if (have_id) ForgetTask(id); // create() registered it; nothing will run for it now
        napi_throw_type_error(env, nullptr, "perform(id, args): invalid arguments");
        return nullptr;
    }
    {
        std::lock_guard<std::mutex> lock(g_tasks_mutex);
        auto found = g_tasks.find(id);
        if (found == g_tasks.end()) {
            napi_throw_error(env, nullptr, "perform: unknown task id");
            return nullptr;
        }
        call->task = found->second;
    }
    call->id = id;
    napi_value promise = nullptr;
    napi_value name = nullptr;
    if (napi_create_promise(env, &call->deferred, &promise) != napi_ok ||
        napi_create_string_utf8(env, "cylcurl.perform", NAPI_AUTO_LENGTH, &name) != napi_ok ||
        napi_create_async_work(env, nullptr, name, Execute, Complete, call.get(), &call->work) != napi_ok) {
        ForgetTask(id);
        napi_throw_error(env, nullptr, "perform: could not start the transfer");
        return nullptr;
    }
    if (napi_queue_async_work(env, call->work) != napi_ok) {
        napi_delete_async_work(env, call->work);
        ForgetTask(id);
        napi_throw_error(env, nullptr, "perform: could not queue the transfer");
        return nullptr;
    }
    call.release(); // Complete owns it now
    return promise;
}

napi_value Cancel(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    int64_t id = 0;
    if (argc < 1 || napi_get_value_int64(env, argv[0], &id) != napi_ok) return nullptr;
    std::lock_guard<std::mutex> lock(g_tasks_mutex);
    auto found = g_tasks.find(id);
    if (found != g_tasks.end()) found->second->canceled.store(true); // An unknown id is a no-op.
    return nullptr;
}

napi_value Version(napi_env env, napi_callback_info) {
    napi_value result = nullptr;
    napi_create_string_utf8(env, curl_version(), NAPI_AUTO_LENGTH, &result);
    return result;
}

napi_value Init(napi_env env, napi_value exports) {
    curl_global_init(CURL_GLOBAL_DEFAULT);
    napi_property_descriptor properties[] = {
        {"create", nullptr, Create, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"perform", nullptr, PerformAsync, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"cancel", nullptr, Cancel, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"version", nullptr, Version, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof properties / sizeof properties[0], properties);
    return exports;
}

napi_module g_module = {1, 0, nullptr, Init, "cylcurlnapi", nullptr, {nullptr}};

} // namespace

extern "C" __attribute__((constructor)) void RegisterCylCurlNapiModule(void) {
    napi_module_register(&g_module);
}
