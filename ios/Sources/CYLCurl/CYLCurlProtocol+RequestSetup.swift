// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+RequestSetup.swift
//  CYLCurl
//
//  Request body and header list of the easy handle.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    // MARK: - curl option setup

    func appendRequestHeader(_ header: String) {
        requestHeaderFields = curl_slist_append(requestHeaderFields, header)
    }

    func populateRequestBody(_ easyHandle: UnsafeMutableRawPointer) {
        let request: URLRequest = frozenRequest
        let method = request.httpMethod ?? kCYLHTTPMethodGet

        // NSURLSession内部会把HTTPBody统一转换到HTTPBodyStream，因此不用单独处理HTTPBody字段
        guard let bodyStream = request.httpBodyStream else {
            if method == kCYLHTTPMethodPut {
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, 0)
            } else if method == kCYLHTTPMethodPost {
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_POSTFIELDSIZE_LARGE, 0)
            } else if method != kCYLHTTPMethodGet && method != kCYLHTTPMethodHead,
                      (request.value(forHTTPHeaderField: "Content-Length") ?? "")
                        .trimmingCharacters(in: .whitespaces) == "0" {
                // PATCH or another method with an explicit `Content-Length: 0`: sent as an empty upload, so the length goes out
                cylcurl_easy_setopt_long(easyHandle, CURLOPT_UPLOAD, 1)
                cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, 0)
            }
            return
        }

        inputStream = bodyStream
        bodyPaused = false
        cylcurl_easy_setopt_prereq_callback(easyHandle, CURLOPT_PREREQFUNCTION, cylCurlPrereqCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_PREREQDATA, opaqueSelf)

        // 用read_cb回调函数来读取需要传输的数据
        cylcurl_easy_setopt_read_callback(easyHandle, CURLOPT_READFUNCTION, cylCurlReadCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_READDATA, opaqueSelf)
        cylcurl_easy_setopt_seek_callback(easyHandle, CURLOPT_SEEKFUNCTION, cylCurlSeekCallback)
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_SEEKDATA, opaqueSelf)

        // Every method with a body other than POST sends it as an upload; CURLOPT_CUSTOMREQUEST keeps the method name.
        let sendsAsUpload = method != kCYLHTTPMethodPost && method != kCYLHTTPMethodPut
            && method != kCYLHTTPMethodGet && method != kCYLHTTPMethodHead
        if sendsAsUpload {
            cylcurl_easy_setopt_long(easyHandle, CURLOPT_UPLOAD, 1)
        }

        guard let contentLength = request.value(forHTTPHeaderField: "Content-Length") else {
            // chunked模式不发送Expect，保持和NSURLSession的行为一致
            appendRequestHeader("Expect:")
            // 未设置Content-Length的情况，把totalBytesExpected设置为-1
            totalBytesExpected = -1
            return
        }

        // No `Expect: 100-continue` either with a length (libcurl adds it above 1 MiB): NSURLSession does not send it, and a
        // server that answers 417 would otherwise give the app two responses.
        appendRequestHeader("Expect:")
        let length = (contentLength as NSString).longLongValue
        totalBytesExpected = length

        if method == kCYLHTTPMethodPut || sendsAsUpload {
            cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_INFILESIZE_LARGE, curl_off_t(length))
            return
        }

        if method == kCYLHTTPMethodGet || method == kCYLHTTPMethodHead {
            // GET/HEAD方法不需要设置body
            return
        }

        // 其他情况，都以POST的方式指定Content-Length
        cylcurl_easy_setopt_off_t(easyHandle, CURLOPT_POSTFIELDSIZE_LARGE, curl_off_t(length))
    }

    // 过滤Accept-Encoding头部，只保留libcurl支持的编码方法（gzip和deflate）
    func filterSupportedEncodings(_ acceptEncoding: String) -> String? {
        if acceptEncoding.isEmpty {
            return nil
        }

        let supported: Set<String> = ["gzip", "deflate", "identity"]
        var filtered: [String] = []

        for encoding in acceptEncoding.components(separatedBy: ",") {
            // 清理每个编码值（去除空格和质量值）
            var clean = encoding.trimmingCharacters(in: .whitespaces)

            // 如果包含质量值（如 "gzip;q=0.8"），只取编码名称部分
            let semicolon = (clean as NSString).range(of: ";")
            if semicolon.location != NSNotFound {
                clean = (clean as NSString).substring(to: semicolon.location).trimmingCharacters(in: .whitespaces)
            }

            if supported.contains(clean.lowercased()) {
                filtered.append(encoding) // 保留原始格式（包括质量值）
            } else {
                cylLogDebug("EC-Headers", "Filtering out unsupported encoding: \(clean)")
            }
        }

        return filtered.isEmpty ? nil : filtered.joined(separator: ",")
    }

    // 将拦截到的request中的header字段，转换为一个curl list
    func convertHeadersToCurlSlist(_ headers: [String: String]) -> UnsafeMutablePointer<curl_slist>? {
        var headerFields: UnsafeMutablePointer<curl_slist>?
        var userAgentPresent = false

        func isHeader(_ key: String, _ name: String) -> Bool {
            return key.caseInsensitiveCompare(name) == .orderedSame
        }

        for (key, value) in headers {
            // Content-Length 用 CURLOPT_POSTFIELDSIZE_LARGE 指定，透传会导致 POST 重定向为 GET 时出错
            if isHeader(key, "Content-Length") {
                continue
            }
            // Accept-Encoding 已在 populateRequestHeader 中单独处理
            if isHeader(key, "Accept-Encoding") {
                continue
            }
            // 跳过内部配置头，不发送给服务器
            if isHeader(key, kCYLCurlConfigurationHeaderKey) {
                continue
            }
            if isHeader(key, "User-Agent") {
                userAgentPresent = true
            }

            let header = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(key);" : "\(key): \(value)"
            headerFields = curl_slist_append(headerFields, header)
        }

        // 如果没有提供User-Agent，则添加默认的
        if !userAgentPresent {
            headerFields = curl_slist_append(headerFields, "User-Agent: CYLCurl/\(kCYLCurlSDKVersion)")
        }

        // 携带版本信息的自定义头
        headerFields = curl_slist_append(headerFields, "x-cylcurl-version: \(kCYLCurlSDKVersion)")

        return headerFields
    }
}
