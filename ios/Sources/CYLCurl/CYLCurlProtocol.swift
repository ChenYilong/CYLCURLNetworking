// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol.swift
//  CYLCurl
//
//  Created by xin yu on 2024/10/29.
//

import Foundation
import CYLCurlShim

@objc(CYLCurlProtocol)
open class CYLCurlProtocol: URLProtocol, @unchecked Sendable {

    var easyHandle: UnsafeMutableRawPointer?
    var inputStream: InputStream?
    var requestHeaderFields: UnsafeMutablePointer<curl_slist>?
    var resolveList: UnsafeMutablePointer<curl_slist>?
    var mappedResolveList: UnsafeMutablePointer<curl_slist>?
    var totalBytesSent: Int64 = 0
    var totalBytesExpected: Int64 = 0
    let currentResponse = CurlHTTPResponse()
    let shouldCancel = CYLCurlAtomicFlag(false)
    var uploadProgressUpdateBlock: CYLCurlUploadProgressUpdateBlock?
    var bodyPaused = false  // network thread only
    var hopAnswered = false  // network thread only: a final status of the current hop has arrived
    var idleLimit = 0                      // seconds, as given to libcurl
    var loadingStarted = DispatchTime.now()  // set by startLoading, before the transfer is enqueued
    var lastMoved = DispatchTime.now()     // network thread only: when body or answer bytes last moved
    var timeoutMark: CYLCurlAtomicFlag?
    private var activityBlock: (@Sendable () -> Void)?
    var validatedResponse: CachedURLResponse?  // the cached answer whose validators the request carries
    var lastHeard = DispatchTime(uptimeNanoseconds: 1)  // network thread only

    func heard() {
        lastHeard = .now()
        lastMoved = .now()
        activityBlock?()
    }
    var metricsObserverBlock: CYLCurlMetricsObserverBlock?
    var resolveDomainTimeInterval: Double = -1
    var usedCustomDNSResolverResult = false
    var receivedResponseData: Data? = Data()
    var resolvedConfiguration: CYLCurlConfiguration!
    // 请求快照，用于隔离外部对原始 request 的修改
    var frozenRequest: URLRequest!
    // 缓存缓冲控制
    var shouldBufferBodyForCache = false
    var bufferedCacheBytes: UInt = 0
    // 时间记录
    let fetchStartDate = Date()
    // 客户端回调线程/RunLoop信息
    var clientThread: Thread?
    var clientRunLoopModes: [String] = []
    // 生命周期与幂等控制
    let clientNotified = CYLCurlAtomicFlag(false) // 保证只通知一次客户端
    let cancelled = CYLCurlAtomicFlag(false)      // 是否已触发取消
    let cleanedUp = CYLCurlAtomicFlag(false)      // 资源是否已清理
    var transactionMetricsResponse: HTTPURLResponse?
    // Redirect hand-over. `handedOver`: this hop has sent its last word (a redirect) and its transfer only drains.
    // `awaitingApp`: the redirect went to the URL loading system, whose answer (stopLoading when it follows) is not yet known.
    let handedOver = CYLCurlAtomicFlag(false)
    let awaitingApp = CYLCurlAtomicFlag(false)
    var redirectResponse: HTTPURLResponse?     // client thread only
    // client thread only: the redirect response was delivered as the response
    var redirectRefused = false
    var redirectGraceOver = false              // client thread only: the grace period passed
    var redirectGraceExtended = false          // client thread only: the timer was late, one more period was given
    var redirectHandedOverAt = Date()          // client thread only
    var redirectBodyTooLarge = false           // client thread only
    // network thread only: the redirect cannot go on, the request ends with this
    var redirectFailure: NSError?
    var heldRedirectBody = Data()              // client thread only: body of the redirect response, until it is decided
    var heldEnd: (succeed: Bool, error: NSError?)?  // client thread only: the transfer ended before it was decided
    var followedHop: CYLCurlProtocol?          // client thread only: the hop that follows this one inside the protocol
    var redirectDepth = 0
    // network thread only: a `Location` that libcurl followed had a user or password
    var redirectCarriedCredentials = false
    // The request body as far as it was read (network thread only), for `seekBody`.
    var bodyReplay = Data()
    var bodyPosition = 0
    var bodyReplayable = true
    var bodyReached = false  // the stream gave end of data
    // Decided once, when the request starts: who follows redirects.
    var followsRedirects = false

    // MARK: - NSURLProtocol overrides

    public override init(request: URLRequest, cachedResponse: CachedURLResponse?, client: URLProtocolClient?) {
        _ = CYLCurlGlobal.setup
        super.init(request: request, cachedResponse: cachedResponse, client: client)
        uploadProgressUpdateBlock = (URLProtocol.property(forKey: kCYLCurlUploadProgressUpdateBlockKey, in: request)
            as? CYLCurlBox<CYLCurlUploadProgressUpdateBlock>)?.value
        timeoutMark = (URLProtocol.property(forKey: kCYLCurlTimeoutMarkKey, in: request) as? CYLCurlBox<CYLCurlAtomicFlag>)?.value
        activityBlock = (URLProtocol.property(forKey: kCYLCurlActivityBlockKey, in: request) as? CYLCurlBox<@Sendable () -> Void>)?.value
        metricsObserverBlock = (URLProtocol.property(forKey: kCYLCurlMetricsObserverBlockKey, in: request)
            as? CYLCurlBox<CYLCurlMetricsObserverBlock>)?.value
    }

    open override func startLoading() {
        loadingStarted = .now()
        // 创建请求快照，隔离外部修改
        frozenRequest = request

        cylLogInfo("EC-Protocol", "Starting request for URL: \(frozenURLString)")

        // 记录客户端调度线程与常用RunLoop模式
        clientThread = Thread.current
        clientRunLoopModes = [RunLoop.Mode.default.rawValue, RunLoop.Mode.common.rawValue]

        // 解析此请求应使用的配置
        guard let configuration = resolveConfiguration() else {
            resolvedConfiguration = CYLCurlConfiguration.defaultConfiguration()  // blank: the default one did not run this
            fail(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled,
                               userInfo: [NSLocalizedDescriptionKey: "The configuration of this request is gone"]))
            return
        }
        resolvedConfiguration = configuration
        followsRedirects = decideWhoFollowsRedirects()

        let hitCachedResponse = freshCachedResponse()

        // `returnCacheDataDontLoad`: the stored answer (also a stale one) or an error, never the network.
        if answersFromCacheOnly && hitCachedResponse == nil {
            fail(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorResourceUnavailable,
                               userInfo: [NSLocalizedDescriptionKey: "The cache has no answer for this request (cachePolicy returnCacheDataDontLoad)"]))
            return
        }

        // 如果使用了缓存，则直接返回
        if let hitCachedResponse {
            deliverCachedResponse(hitCachedResponse)
            return
        }

        // 原始的网络请求处理逻辑
        guard let easyHandle = curl_easy_init() else {
            let error = NSError(domain: "fail to init easy handle.", code: -1)
            cylLogError("EC-Protocol", "Failed to create easy handle for URL: \(frozenURLString)")
            fail(with: error)
            return
        }
        self.easyHandle = easyHandle

        cylLogDebug("EC-Protocol", "Easy handle created successfully for URL: \(frozenURLString)")

        if let error = prepareEasyHandle(easyHandle) {
            cylLogError("EC-Protocol", "Failed to configure easy handle: \(error.localizedDescription)")
            // handle 未添加到 multi，需手动 cleanup 避免泄漏
            curl_easy_cleanup(easyHandle)
            self.easyHandle = nil
            fail(with: error)
            return
        }

        let hooks = transferHooks()
        CYLCurlManager.shared?.enqueue(easyHandle: easyHandle, url: frozenURLString, loaderTimeout: frozenRequest.timeoutInterval,
                                       hooks: hooks) { succeed, error, metrics in
            self.transferDidComplete(succeed: succeed, error: error, metrics: metrics)
        }
    }

    open override func stopLoading() {
        shouldCancel.value = true
        cancelled.value = true
        // 提醒网络线程尽快从 curl_multi_wait 唤醒，进入 progress 回调并中止
        CYLCurlManager.shared?.wakeup()

        // 非阻塞：立即返回。客户端取消通知切回调度线程且保证只发一次
        // 注意：这里不调用 cleanupIfNeeded，因为 curl 可能仍在访问 requestHeaderFields/resolveList，
        // 资源清理统一由 Manager 的 completion 回调触发，确保 curl 已完成处理
        invokeOnClientThread {
            self.followedHop?.stopLoading()
            if self.handedOver.value {
                // After a redirect was handed on, this hop says nothing more: the app followed it (or cancelled the task).
                _ = self.clientNotified.setIfNeeded()
                return
            }
            if !self.clientNotified.setIfNeeded() {
                return
            }
            self.client?.urlProtocol(self, didFailWithError: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled))
        }
    }
}
