// [EN] Typed wrappers for libcurl's variadic functions, which Swift cannot call. Wrappers only.
// [CN] libcurl 可变参数函数的定参封装（Swift 无法直接调用可变参数函数）。只放封装。
#ifndef CYLCurlShim_h
#define CYLCurlShim_h

#include <curl/curl.h>

// CURLVERSION_NOW is a macro alias that Swift does not import.
curl_version_info_data *cylcurl_version_info_now(void);

CURLcode cylcurl_easy_setopt_long(CURL *handle, CURLoption option, long value);
CURLcode cylcurl_easy_setopt_off_t(CURL *handle, CURLoption option, curl_off_t value);
CURLcode cylcurl_easy_setopt_string(CURL *handle, CURLoption option, const char *value);
CURLcode cylcurl_easy_setopt_pointer(CURL *handle, CURLoption option, void *value);
CURLcode cylcurl_easy_setopt_slist(CURL *handle, CURLoption option, struct curl_slist *value);
// Header and body callbacks share the curl_write_callback type.
CURLcode cylcurl_easy_setopt_write_callback(CURL *handle, CURLoption option, curl_write_callback value);
CURLcode cylcurl_easy_setopt_read_callback(CURL *handle, CURLoption option, curl_read_callback value);
CURLcode cylcurl_easy_setopt_seek_callback(CURL *handle, CURLoption option, curl_seek_callback value);
CURLcode cylcurl_easy_setopt_prereq_callback(CURL *handle, CURLoption option, curl_prereq_callback value);
CURLcode cylcurl_easy_setopt_xferinfo_callback(CURL *handle, CURLoption option, curl_xferinfo_callback value);
CURLcode cylcurl_easy_setopt_debug_callback(CURL *handle, CURLoption option, curl_debug_callback value);

CURLcode cylcurl_easy_getinfo_long(CURL *handle, CURLINFO info, long *value);
CURLcode cylcurl_easy_getinfo_double(CURL *handle, CURLINFO info, double *value);
CURLcode cylcurl_easy_getinfo_off_t(CURL *handle, CURLINFO info, curl_off_t *value);
CURLcode cylcurl_easy_getinfo_string(CURL *handle, CURLINFO info, char **value);

CURLMcode cylcurl_multi_setopt_long(CURLM *handle, CURLMoption option, long value);

CURLSHcode cylcurl_share_setopt_data(CURLSH *handle, CURLSHoption option, curl_lock_data value);
CURLSHcode cylcurl_share_setopt_lock_function(CURLSH *handle, CURLSHoption option, curl_lock_function value);
CURLSHcode cylcurl_share_setopt_unlock_function(CURLSH *handle, CURLSHoption option, curl_unlock_function value);

#endif
