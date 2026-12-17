cmake_minimum_required(VERSION 3.22.1)
project(cylcurljni C)

# libcylcurl.so (curl 8.17.0 + OpenSSL + nghttp2) is built by scripts/build-libcurl-android.sh.
set(CYL_LIBCURL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../Binaries/android/libcurl")
add_library(cylcurl SHARED IMPORTED)
set_target_properties(cylcurl PROPERTIES IMPORTED_LOCATION "${CYL_LIBCURL_DIR}/${ANDROID_ABI}/libcylcurl.so")

add_library(cylcurljni SHARED cyl_curl_jni.c)
target_include_directories(cylcurljni PRIVATE "${CYL_LIBCURL_DIR}/include")
target_compile_options(cylcurljni PRIVATE -Wall -Wextra -Werror)
target_link_libraries(cylcurljni cylcurl)
target_link_options(cylcurljni PRIVATE "-Wl,-z,max-page-size=16384")
