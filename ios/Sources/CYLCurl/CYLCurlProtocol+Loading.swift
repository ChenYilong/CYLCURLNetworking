// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Loading.swift
//  CYLCurl
//
//  The start and the end of a transfer.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    /// The stored answer that can be given at once, without the network.
    func freshCachedResponse() -> CachedURLResponse? {
        // 检查是否启用缓存以及是否是可缓存的请求
        var hitCachedResponse: CachedURLResponse?

        if cacheLookupAllowed,
           let cachedResponse = CYLCurlGlobal.responseCache.cachedResponse(for: frozenRequest) {
            let isFresh = cachedResponse.cylIsResponseStillFresh(for: frozenRequest)
            let requiresRevalidation = cachedResponse.cylRequiresRevalidation()

            if (isFresh && !requiresRevalidation) || answersFromCacheOnly {
                // 响应是新鲜的，且不需要因为 no-cache 等指令而重新验证
                hitCachedResponse = cachedResponse
                cylLogInfo("EC-Cache", "Cache hit for request: \(frozenURLString)")
            } else {
                // 陈旧或需要重新验证，条件请求头将在后续步骤中添加
                cylLogDebug("EC-Cache", "Cache validation: fresh=\(isFresh ? 1 : 0), requires_revalidation=\(requiresRevalidation ? 1 : 0)")
            }
        }
        return hitCachedResponse
    }

    func deliverCachedResponse(_ hitCachedResponse: CachedURLResponse) {
        reportCacheHitMetrics(with: hitCachedResponse)
        invokeOnClientThread {
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didReceive: hitCachedResponse.response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: hitCachedResponse.data)
            self.client?.urlProtocolDidFinishLoading(self)
            self.cleanupIfNeeded()
        }
    }

    func transferHooks() -> CYLCurlTransferHooks {
        // completion 强引用 self，保证传给 libcurl 的 unretained 指针在传输期间有效
        let hooks = CYLCurlTransferHooks(isCancelled: { self.isCancelRequested },
                                         ownerTimedOut: { self.timeoutMark?.value == true },
                                         body: CYLCurlUploadBody(state: { self.bodyState }, resume: { self.bodyPaused = false },
                                                                 answered: { self.hopAnswered }, rewind: {
                                                                     self.inputStream != nil && self.seekBody(offset: 0, origin: SEEK_SET) == CURL_SEEKFUNC_OK
                                                                 }, readToEnd: { self.bodyReached }),
                                         lastHeard: { self.lastHeard },
                                         // Without the app's DNS resolver: its time says nothing about a connection.
                                         started: loadingStarted + max(0, resolveDomainTimeInterval))
        return hooks
    }

    func fail(with error: NSError) {
        reportEarlyFailure(error)
        invokeOnClientThread {
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didFailWithError: error)
            self.cleanupIfNeeded()
        }
    }

    func transferDidComplete(succeed: Bool, error: NSError?, metrics: CYLCurlMetricsData?) {
        // The redirect could not go on (limit, a body that cannot be sent again): that is how the request ends.
        let succeed = succeed && redirectFailure == nil
        let error = redirectFailure ?? error
        // A hop that was handed on has done its work: the abort that follows `stopLoading` is not a failure of it.
        let aborted = handedOver.value && cancelled.value
        reportNetworkMetric(with: metrics, success: succeed || aborted, error: aborted ? nil : error)

        // 从 metrics 获取重定向信息（在 Manager 中 curl_easy_cleanup 之前已提取）
        let redirectCount = metrics?.redirectCount ?? 0

        // 如果发生重定向，获取最终URL
        var effectiveURL = frozenRequest.url
        if redirectCount > 0 {
            effectiveURL = metrics?.effectiveURL.flatMap(Self.hopURL)
        }

        // 如果请求成功且状态码可缓存，则尝试缓存响应（仅在内存中曾经缓冲成功时）
        // libcurl leaves user and password out of the effective URL, which is the cache key after a redirect: an answer
        // that was fetched with them would be given to a request without them.
        let answersCredentials = redirectCount > 0 && (redirectCarriedCredentials || hasUserInfo(frozenRequest.url))

        if succeed,
           !answersCredentials,
           isPotentiallyCacheableStatusCode(currentResponse.statusCode),
           cacheUsable,
           let data = receivedResponseData,
           let url = effectiveURL,
           let httpResponse = HTTPURLResponse(url: url,
                                              statusCode: currentResponse.statusCode,
                                              httpVersion: currentResponse.httpVersion,
                                              headerFields: currentResponse.headers) {
            var cacheKeyRequest: URLRequest = frozenRequest
            if redirectCount > 0 {
                // 重定向场景：使用最终URL作为缓存键
                cacheKeyRequest.url = url
                cylLogInfo("EC-Cache", "Response cached for redirected URL: \(url.absoluteString) (original: \(frozenURLString))")
            } else {
                cylLogInfo("EC-Cache", "Response cached for URL: \(frozenURLString)")
            }
            CYLCurlGlobal.responseCache.cache(response: httpResponse,
                                              data: data,
                                              for: cacheKeyRequest,
                                              httpVersion: currentResponse.httpVersion)
        }

        invokeOnClientThread {
            if self.awaitingApp.value && !self.redirectRefused && !self.clientNotified.value {
                // The app has not said yet whether it follows the redirect: the ending waits for that.
                self.heldEnd = (succeed, error)
                self.settleRedirect()
            } else {
                self.notifyEnd(succeed: succeed, error: error)
            }
            // 无论是否通知客户端，都必须清理资源（curl 此时已完成处理）
            self.cleanupIfNeeded()
        }
    }

    /// 仅在尚未通知客户端时发送结束回调
    func notifyEnd(succeed: Bool, error: NSError?) {
        guard clientNotified.setIfNeeded() else { return }
        if cancelled.value {
            cylLogInfo("EC-Protocol", "Request cancelled, notifying client")
            client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        } else if succeed {
            cylLogDebug("EC-Protocol", "Request processing completed with status: \(currentResponse.statusCode)")
            client?.urlProtocolDidFinishLoading(self)
        } else {
            let failure = error ?? NSError(domain: "CYLCurlManager", code: -1)
            let curlCode = failure.userInfo["CYLCurlErrorCodeKey"].map { "\($0)" } ?? "none"
            cylLogError("EC-Protocol", "Request failed: \(failure.localizedDescription) (NSURLError=\(failure.code), CURLcode=\(curlCode))")
            client?.urlProtocol(self, didFailWithError: failure)
        }
    }
}
