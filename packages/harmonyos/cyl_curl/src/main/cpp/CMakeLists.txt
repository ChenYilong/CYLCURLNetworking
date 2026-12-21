# Unverified: written without DevEco Studio (2026-12-18).
cmake_minimum_required(VERSION 3.5.0)
project(cylcurlnapi CXX)
# Prebuilt by scripts/build-libcurl-harmonyos.sh. Six levels up from this folder is the repository root.
set(CYL_LIBCURL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../Binaries/harmonyos/libcurl")
add_library(cylcurl SHARED IMPORTED)
set_target_properties(cylcurl PROPERTIES IMPORTED_LOCATION "${CYL_LIBCURL_DIR}/${OHOS_ARCH}/libcylcurl.so")
add_library(cylcurlnapi SHARED cyl_curl_napi.cpp)
target_compile_features(cylcurlnapi PRIVATE cxx_std_17)
target_include_directories(cylcurlnapi PRIVATE "${CYL_LIBCURL_DIR}/include")
# The OpenHarmony toolchain passes --gcc-toolchain, which clang reports as unused: not a finding in this code.
target_compile_options(cylcurlnapi PRIVATE -Wall -Wextra -Werror -Wno-unused-command-line-argument)
target_link_libraries(cylcurlnapi PUBLIC libace_napi.z.so cylcurl)
