// The rule for sending an upload once more, without libcurl so that it can be tested on its own
// (scripts/verify-harmonyos/host/resend_test.c). The same file is in the other libcurl bridge.
#ifndef CYL_RESEND_H
#define CYL_RESEND_H

// One send of libcurl 8.24.0 holds up to its upload buffer (CURLOPT_UPLOAD_BUFFERSIZE, 64 KiB by default), and a send that
// fails is not counted in CURLINFO_SIZE_UPLOAD_T. With more than this still uncounted, the body was not read to its end.
#define CYL_UPLOAD_BUFFER_BYTES 65536

// A server that resets a reused connection while the body is being sent ends libcurl with CURLE_SEND_ERROR. libcurl sends
// a request again by itself after such an error only in its DO state (multi.c), not once the body is going out. It can be
// sent once more on a new connection when the server cannot have the whole request: on HTTP/2 the same error can come
// after the body was delivered, and a POST would arrive twice.
static inline int cyl_may_send_again(int send_error, long new_connections, long redirects, long long answered,
                                     long long sent, long long body_size, int canceled) {
    return send_error && !canceled && new_connections == 0 && redirects == 0 && answered == 0 &&
           body_size - sent > CYL_UPLOAD_BUFFER_BYTES;
}

#endif
