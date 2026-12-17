// [EN] JNI bridge from CYLCurlEngine (Kotlin) to libcurl: one easy handle per request, run on the caller's thread.
// [CN] CYLCurlEngine 到 libcurl 的 JNI 桥：每个请求一个 easy handle，在调用线程上执行。
#include <jni.h>
#include <curl/curl.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    atomic_int canceled;
} cyl_handle;

typedef struct {
    char *data;
    size_t size;
    int failed;
} cyl_buffer;

static size_t cyl_append(char *chunk, size_t size, size_t count, void *user) {
    cyl_buffer *buffer = user;
    size_t length = size * count;
    char *grown = realloc(buffer->data, buffer->size + length + 1);
    if (grown == NULL) {
        buffer->failed = 1;
        return 0; // curl stops with CURLE_WRITE_ERROR.
    }
    memcpy(grown + buffer->size, chunk, length);
    buffer->data = grown;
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
    jmethodID valueOf = (*env)->GetStaticMethodID(env, type, "valueOf", "(I)Ljava/lang/Integer;");
    return (*env)->CallStaticObjectMethod(env, type, valueOf, (jint) value);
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
    return (jlong) (intptr_t) handle;
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_cancel(JNIEnv *env, jclass type, jlong handle) {
    (void) env; (void) type;
    atomic_store(&((cyl_handle *) (intptr_t) handle)->canceled, 1);
}

JNIEXPORT void JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_destroy(JNIEnv *env, jclass type, jlong handle) {
    (void) env; (void) type;
    free((cyl_handle *) (intptr_t) handle);
}

JNIEXPORT jstring JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_version(JNIEnv *env, jclass type) {
    (void) type;
    return (*env)->NewStringUTF(env, curl_version());
}

// Returns {Integer status, String final URL, byte[] raw header lines, byte[] body, Integer CURL_HTTP_VERSION_*},
// or throws IOException ("Canceled" after cancel).
JNIEXPORT jobjectArray JNICALL
Java_com_chenyilong_cylnetworking_curl_CYLCurlNative_perform(
        JNIEnv *env, jclass type, jlong handle_value, jstring url, jstring method, jobjectArray headers,
        jbyteArray body, jlong connect_timeout_ms, jboolean follow_redirects, jbyteArray ca_pem) {
    (void) type;
    cyl_handle *handle = (cyl_handle *) (intptr_t) handle_value;
    CURL *curl = curl_easy_init();
    if (curl == NULL) {
        cyl_throw(env, "curl_easy_init failed");
        return NULL;
    }
    char error[CURL_ERROR_SIZE] = {0};
    cyl_buffer received_headers = {0}, received_body = {0};
    struct curl_slist *header_list = NULL;
    jobjectArray result = NULL;

    const char *url_chars = (*env)->GetStringUTFChars(env, url, NULL);
    const char *method_chars = (*env)->GetStringUTFChars(env, method, NULL);
    jbyte *body_bytes = body != NULL ? (*env)->GetByteArrayElements(env, body, NULL) : NULL;
    jbyte *ca_bytes = ca_pem != NULL ? (*env)->GetByteArrayElements(env, ca_pem, NULL) : NULL;

    jsize header_count = (*env)->GetArrayLength(env, headers);
    for (jsize i = 0; i < header_count; i++) {
        jstring line = (jstring) (*env)->GetObjectArrayElement(env, headers, i);
        const char *chars = (*env)->GetStringUTFChars(env, line, NULL);
        header_list = curl_slist_append(header_list, chars);
        (*env)->ReleaseStringUTFChars(env, line, chars);
        (*env)->DeleteLocalRef(env, line);
    }

    curl_easy_setopt(curl, CURLOPT_URL, url_chars);
    curl_easy_setopt(curl, CURLOPT_ERRORBUFFER, error);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, header_list);
    curl_easy_setopt(curl, CURLOPT_ACCEPT_ENCODING, ""); // Every encoding libcurl can decode; the body is decoded.
    curl_easy_setopt(curl, CURLOPT_SSLVERSION, CURL_SSLVERSION_TLSv1_2); // NOSONAR TLS 1.2 is the minimum; known c:S4423 false positive.
    curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, (long) CURL_HTTP_VERSION_2TLS);
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl, CURLOPT_REDIR_PROTOCOLS_STR, "http,https");
    if (follow_redirects) {
        curl_easy_setopt(curl, CURLOPT_FOLLOWLOCATION, 3L); // CURLFOLLOW_OBEYCODE: a 303 becomes GET for any method.
        curl_easy_setopt(curl, CURLOPT_MAXREDIRS, 20L);     // The same limit as OkHttp.
    }
    if (connect_timeout_ms > 0) curl_easy_setopt(curl, CURLOPT_CONNECTTIMEOUT_MS, (long) connect_timeout_ms);
    if (ca_bytes != NULL) {
        struct curl_blob blob = {ca_bytes, (size_t) (*env)->GetArrayLength(env, ca_pem), CURL_BLOB_COPY};
        curl_easy_setopt(curl, CURLOPT_CAINFO_BLOB, &blob);
    }

    if (strcmp(method_chars, "HEAD") == 0) {
        curl_easy_setopt(curl, CURLOPT_NOBODY, 1L);
    } else if (strcmp(method_chars, "GET") != 0) {
        if (body_bytes != NULL) {
            curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t) (*env)->GetArrayLength(env, body));
            curl_easy_setopt(curl, CURLOPT_POSTFIELDS, (const char *) body_bytes);
        }
        if (strcmp(method_chars, "POST") != 0) curl_easy_setopt(curl, CURLOPT_CUSTOMREQUEST, method_chars);
    }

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
        char message[CURL_ERROR_SIZE + 64];
        snprintf(message, sizeof message, "curl error %d: %s", (int) code,
                 error[0] != '\0' ? error : curl_easy_strerror(code));
        cyl_throw(env, message);
    } else if (received_body.failed || received_headers.failed) {
        cyl_throw(env, "out of memory");
    } else {
        long status = 0, version = 0;
        char *final_url = NULL;
        curl_easy_getinfo(curl, CURLINFO_RESPONSE_CODE, &status);
        curl_easy_getinfo(curl, CURLINFO_HTTP_VERSION, &version);
        curl_easy_getinfo(curl, CURLINFO_EFFECTIVE_URL, &final_url);
        result = (*env)->NewObjectArray(env, 5, (*env)->FindClass(env, "java/lang/Object"), NULL);
        if (result != NULL) {
            (*env)->SetObjectArrayElement(env, result, 0, cyl_integer(env, status));
            (*env)->SetObjectArrayElement(env, result, 1, (*env)->NewStringUTF(env, final_url != NULL ? final_url : url_chars));
            (*env)->SetObjectArrayElement(env, result, 2, cyl_bytes(env, &received_headers));
            (*env)->SetObjectArrayElement(env, result, 3, cyl_bytes(env, &received_body));
            (*env)->SetObjectArrayElement(env, result, 4, cyl_integer(env, version));
        }
    }

    curl_easy_cleanup(curl);
    curl_slist_free_all(header_list);
    free(received_headers.data);
    free(received_body.data);
    (*env)->ReleaseStringUTFChars(env, url, url_chars);
    (*env)->ReleaseStringUTFChars(env, method, method_chars);
    if (body_bytes != NULL) (*env)->ReleaseByteArrayElements(env, body, body_bytes, JNI_ABORT);
    if (ca_bytes != NULL) (*env)->ReleaseByteArrayElements(env, ca_pem, ca_bytes, JNI_ABORT);
    return result;
}
