// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlManager+Finish.swift
//  CYLCurl
//
//  Running transfers, their end and its metrics.
//

import Foundation
import CYLCurlShim

// MARK: - CURLcode to NSURLError Conversion

// 将 CURLcode 转换为 NSURLErrorDomain 的错误码
// 返回 nil 表示无法映射，保持原样
private func convertCurlCodeToNSURLErrorCode(_ curlCode: CURLcode) -> Int? {
    switch curlCode {
    case CURLE_UNSUPPORTED_PROTOCOL: return NSURLErrorUnsupportedURL                   // 1 → -1002
    case CURLE_URL_MALFORMAT: return NSURLErrorBadURL                                 // 3 → -1000
    case CURLE_COULDNT_RESOLVE_PROXY: return NSURLErrorDNSLookupFailed                // 5 → -1006
    case CURLE_COULDNT_RESOLVE_HOST: return NSURLErrorDNSLookupFailed                 // 6 → -1006
    case CURLE_COULDNT_CONNECT: return NSURLErrorCannotConnectToHost                  // 7 → -1004
    case CURLE_WEIRD_SERVER_REPLY: return NSURLErrorBadServerResponse                 // 8 → -1011
    case CURLE_HTTP2: return NSURLErrorBadServerResponse                              // 16 → -1011
    case CURLE_PARTIAL_FILE: return NSURLErrorNetworkConnectionLost                   // 18 → -1005
    case CURLE_OPERATION_TIMEDOUT: return NSURLErrorTimedOut                          // 28 → -1001
    case CURLE_SSL_CONNECT_ERROR: return NSURLErrorSecureConnectionFailed             // 35 → -1200
    case CURLE_ABORTED_BY_CALLBACK: return NSURLErrorCancelled                        // 42 → -999
    case CURLE_TOO_MANY_REDIRECTS: return NSURLErrorHTTPTooManyRedirects              // 47 → -1007
    case CURLE_GOT_NOTHING: return NSURLErrorZeroByteResource                         // 52 → -1014
    case CURLE_SEND_ERROR: return NSURLErrorNetworkConnectionLost                     // 55 → -1005
    case CURLE_RECV_ERROR: return NSURLErrorNetworkConnectionLost                     // 56 → -1005
    case CURLE_SSL_CERTPROBLEM: return NSURLErrorClientCertificateRejected            // 58 → -1205
    case CURLE_PEER_FAILED_VERIFICATION: return NSURLErrorServerCertificateUntrusted  // 60 → -1202
    case CURLE_BAD_CONTENT_ENCODING: return NSURLErrorCannotDecodeContentData         // 61 → -1016
    case CURLE_SEND_FAIL_REWIND: return NSURLErrorRequestBodyStreamExhausted            // 65 → -1021
    case CURLE_FILESIZE_EXCEEDED: return NSURLErrorDataLengthExceedsMaximum           // 63 → -1103
    case CURLE_LOGIN_DENIED: return NSURLErrorUserAuthenticationRequired              // 67 → -1013
    case CURLE_SSL_CACERT_BADFILE: return NSURLErrorServerCertificateUntrusted        // 77 → -1202
    case CURLE_SSL_PINNEDPUBKEYNOTMATCH: return NSURLErrorServerCertificateUntrusted  // 90 → -1202
    case CURLE_SSL_INVALIDCERTSTATUS: return NSURLErrorServerCertificateUntrusted     // 91 → -1202
    case CURLE_HTTP2_STREAM: return NSURLErrorBadServerResponse                       // 92 → -1011
    case CURLE_HTTP3: return NSURLErrorBadServerResponse                              // 95 → -1011
    case CURLE_PROXY: return NSURLErrorCannotConnectToHost                            // 97 → -1004
    default: return nil
    }
}

extension CYLCurlManager {
    func processCurlMessages() {
        var stillRunning: Int32 = 0
        var msgsLeft: Int32 = 0

        var result = CURLM_OK
        repeat {
            result = curl_multi_perform(multiHandle, &stillRunning)
        } while result == CURLM_CALL_MULTI_PERFORM

        if result != CURLM_OK {
            cylLogError("EC-Manager", "curl_multi_perform failed: \(String(cString: curl_multi_strerror(result)))")
            return
        }

        while let msg = curl_multi_info_read(multiHandle, &msgsLeft) {
            guard msg.pointee.msg == CURLMSG_DONE, let easy = msg.pointee.easy_handle else { continue }

            // msg 在移除 handle 后失效，先取出结果
            finish(easy, code: msg.pointee.data.result)
        }

        endCancelledTransfers()
    }

    func resumePausedBodies() {
        var expired: [UnsafeMutableRawPointer] = []
        for request in requestsByHandle.values {
            switch request.body?.state() ?? .flowing {
            case .ready:
                bodyWaitMs = 1
                request.body?.resume()
                curl_easy_pause(request.easy, CURLPAUSE_CONT)  // it may call the read callback at once
            case .expired: expired.append(request.easy)
            case .flowing, .waiting: break
            }
        }
        // libcurl does not check the low speed while a direction is paused.
        for easy in expired { finish(easy, code: CURLE_OPERATION_TIMEDOUT, endedHere: true) }
    }

    // libcurl 8.24.0 calls the progress callback only once a connection is up, so a transfer cancelled during DNS,
    // connect or TLS is ended here, between multi calls.
    func endCancelledTransfers() {
        for easy in requestsByHandle.filter({ $0.value.isCancelled() }).map(\.key) {
            finish(easy, code: CURLE_ABORTED_BY_CALLBACK, endedHere: true)
        }
    }

    // libcurl 8.24.0 sends a request again on a send error only from its DO state (`lib/multi.c`, `multistate_do`), not
    // while it performs the transfer, so an upload cut while its body goes out fails. It is sent again here only while the
    // body was not read to its end, so the server cannot have all of it: on HTTP/2 the error can also come after that.
    static func maySendAgain(code: CURLcode, sentAgain: Bool, newConnections: Int, answerBytes: Int, redirects: Int,
                             bodyReadToEnd: Bool) -> Bool {
        // Only without a redirect behind it (the handle would start again at the first URL) and before any answer.
        code == CURLE_SEND_ERROR && !sentAgain && !bodyReadToEnd && newConnections == 0 && answerBytes == 0 && redirects == 0
    }

    private func sendAgain(_ easy: UnsafeMutableRawPointer, code: CURLcode) -> Bool {
        guard code == CURLE_SEND_ERROR, let request = requestsByHandle[easy], !request.isCancelled(), let body = request.body else { return false }
        var newConnections = 0
        var answerBytes = 0
        var redirects = 0
        cylcurl_easy_getinfo_long(easy, CURLINFO_NUM_CONNECTS, &newConnections)
        cylcurl_easy_getinfo_long(easy, CURLINFO_HEADER_SIZE, &answerBytes)
        cylcurl_easy_getinfo_long(easy, CURLINFO_REDIRECT_COUNT, &redirects)
        guard Self.maySendAgain(code: code, sentAgain: request.sentAgain, newConnections: newConnections, answerBytes: answerBytes,
                                redirects: redirects, bodyReadToEnd: body.readToEnd()), body.rewind() else { return false }
        request.sentAgain = true
        curl_multi_remove_handle(multiHandle, easy)
        cylcurl_easy_setopt_long(easy, CURLOPT_FRESH_CONNECT, 1)
        guard curl_multi_add_handle(multiHandle, easy) == CURLM_OK else { return false }
        cylLogInfo("EC-Manager", "The reused connection failed while the body was sent: sending again on a new one")
        return true
    }

    private func finish(_ easy: UnsafeMutableRawPointer, code: CURLcode, endedHere: Bool = false) {
        if sendAgain(easy, code: code) { return }
        let request = requestsByHandle.removeValue(forKey: easy)

        let succeeded = (code == CURLE_OK)
        var error: NSError?

        // 获取请求的URL以便记录日志
        var urlp: UnsafeMutablePointer<CChar>?
        cylcurl_easy_getinfo_string(easy, CURLINFO_EFFECTIVE_URL, &urlp)
        let url = urlp.flatMap { String(validatingUTF8: $0) } ?? request?.url ?? "unknown URL"

        // 获取响应状态码
        var responseCode = 0
        cylcurl_easy_getinfo_long(easy, CURLINFO_RESPONSE_CODE, &responseCode)

        if succeeded {
            cylLogDebug("EC-Manager", "Transfer completed successfully for URL: \(url) (HTTP \(responseCode))")
        } else {
            let message = String(cString: curl_easy_strerror(code))
            cylLogError("EC-Manager", "Transfer failed for URL: \(url) - \(message)")

            let userInfo: [String: Any] = [
                NSLocalizedDescriptionKey: message,
                NSURLErrorFailingURLStringErrorKey: url,
                kCYLCurlErrorCodeKey: Int(code.rawValue),
            ]
            if let nsErrorCode = convertCurlCodeToNSURLErrorCode(code) {
                error = NSError(domain: NSURLErrorDomain, code: nsErrorCode, userInfo: userInfo)
            } else {
                error = wrappedError(code: Int(code.rawValue), userInfo: userInfo)
            }
        }

        let metrics = extractMetrics(easy)
        if metrics.effectiveURL == nil { metrics.effectiveURL = request?.url }
        // libcurl has no total time for a transfer it did not end itself (cancelled during DNS, connect or TLS), or only
        // the time of the hops before (cancelled while a redirect target connects); nor for a URL it refused.
        if endedHere || metrics.totalTime == 0 || request?.sentAgain == true, let enqueued = request?.enqueued {
            metrics.totalTime = max(metrics.totalTime, Double(DispatchTime.now().uptimeNanoseconds - enqueued.uptimeNanoseconds) / 1e9)
        }

        curl_multi_remove_handle(multiHandle, easy)
        // The URL loading system's timeout arrives as a cancel: that long without a byte from the server counts as one, before
        // the response and in the middle of its body.
        let gaveUp = code == CURLE_ABORTED_BY_CALLBACK && request.map {
            let since = max($0.lastHeard().uptimeNanoseconds, $0.started.uptimeNanoseconds)
            return $0.loaderTimeout > 0 && Double(DispatchTime.now().uptimeNanoseconds - since) / 1e9 >= $0.loaderTimeout - 0.5
        } == true
        // Only a transfer that had a connection says anything about the pool: a connect or lookup that timed out does not.
        var preTransfer = 0.0
        cylcurl_easy_getinfo_double(easy, CURLINFO_PRETRANSFER_TIME, &preTransfer)
        let ownerGaveUp = code == CURLE_ABORTED_BY_CALLBACK && request.map { !$0.ownerTimedOutBeforeStart && $0.ownerTimedOut() } == true
        let timedOut = code == CURLE_OPERATION_TIMEDOUT || gaveUp || ownerGaveUp
        // Paused with no answer yet: the app has not written its body, and the connection is not to blame.
        let bodyStalled = request?.body.map { $0.state() != .flowing && !$0.answered() } == true
        // A server can reset each further stream of one connection (92, 16): the connection is not used again either.
        // An app that stopped writing its body says nothing about the connection.
        if (timedOut && !bodyStalled && preTransfer > 0) || code == CURLE_HTTP2_STREAM || code == CURLE_HTTP2 {
            // Once per connection: its other streams fail later, and connections opened since must stay.
            var connection: curl_off_t = -1
            cylcurl_easy_getinfo_off_t(easy, CURLINFO_CONN_ID, &connection)
            if connection < 0 || droppedConnections.insert(connection).inserted { dropPooledConnections() }
        }
        // easy 句柄必须在从 multi 中移除后再 cleanup，避免并发销毁
        curl_easy_cleanup(easy)
        cylLogDebug("EC-Manager", "Removed easy handle from multi handle (remaining: \(requestsByHandle.count))")

        if let completion = request?.completion {
            let failure = error
            DispatchQueue.global(qos: .default).async {
                completion(succeeded, failure, metrics)
            }
        }
    }

    // cleanup 前必须调用，避免访问已释放的 easy 句柄
    private func extractMetrics(_ easy: UnsafeMutableRawPointer) -> CYLCurlMetricsData {
        let metrics = CYLCurlMetricsData()

        var usedProxy = 0
        var uploadBytes: curl_off_t = 0
        var downloadBytes: curl_off_t = 0
        var primaryIP: UnsafeMutablePointer<CChar>?
        var localIP: UnsafeMutablePointer<CChar>?

        cylcurl_easy_getinfo_double(easy, CURLINFO_NAMELOOKUP_TIME, &metrics.nameLookupTime)
        cylcurl_easy_getinfo_double(easy, CURLINFO_CONNECT_TIME, &metrics.connectTime)
        cylcurl_easy_getinfo_double(easy, CURLINFO_APPCONNECT_TIME, &metrics.appConnectTime)
        cylcurl_easy_getinfo_double(easy, CURLINFO_PRETRANSFER_TIME, &metrics.preTransferTime)
        cylcurl_easy_getinfo_double(easy, CURLINFO_STARTTRANSFER_TIME, &metrics.startTransferTime)
        cylcurl_easy_getinfo_double(easy, CURLINFO_TOTAL_TIME, &metrics.totalTime)
        cylcurl_easy_getinfo_long(easy, CURLINFO_HTTP_VERSION, &metrics.httpVersion)
        cylcurl_easy_getinfo_string(easy, CURLINFO_PRIMARY_IP, &primaryIP)
        cylcurl_easy_getinfo_long(easy, CURLINFO_PRIMARY_PORT, &metrics.primaryPort)
        cylcurl_easy_getinfo_string(easy, CURLINFO_LOCAL_IP, &localIP)
        cylcurl_easy_getinfo_long(easy, CURLINFO_LOCAL_PORT, &metrics.localPort)
        cylcurl_easy_getinfo_long(easy, CURLINFO_NUM_CONNECTS, &metrics.numConnects)
        cylcurl_easy_getinfo_long(easy, CURLINFO_REQUEST_SIZE, &metrics.requestSize)
        cylcurl_easy_getinfo_long(easy, CURLINFO_HEADER_SIZE, &metrics.headerSize)
        cylcurl_easy_getinfo_off_t(easy, CURLINFO_SIZE_UPLOAD_T, &uploadBytes)
        cylcurl_easy_getinfo_off_t(easy, CURLINFO_SIZE_DOWNLOAD_T, &downloadBytes)
        cylcurl_easy_getinfo_long(easy, CURLINFO_USED_PROXY, &usedProxy)

        // 重定向信息 - 必须在 curl_easy_cleanup 之前提取
        var effectiveURL: UnsafeMutablePointer<CChar>?
        cylcurl_easy_getinfo_long(easy, CURLINFO_REDIRECT_COUNT, &metrics.redirectCount)
        cylcurl_easy_getinfo_string(easy, CURLINFO_EFFECTIVE_URL, &effectiveURL)

        metrics.primaryIP = primaryIP.flatMap { String(validatingUTF8: $0) }
        metrics.localIP = localIP.flatMap { String(validatingUTF8: $0) }
        metrics.usedProxy = (usedProxy != 0)
        metrics.uploadBytes = Int64(uploadBytes)
        metrics.downloadBytes = Int64(downloadBytes)
        metrics.effectiveURL = effectiveURL.flatMap { String(validatingUTF8: $0) }

        return metrics
    }
}
