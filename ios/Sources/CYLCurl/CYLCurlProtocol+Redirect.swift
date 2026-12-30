// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+Redirect.swift
//  CYLCurl
//
//  Redirect hand-over and following.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    /// [EN] Delivers a handed-over redirect as the response of this request, once the grace period passed, the transfer
    /// ended and the app has not followed: the redirect response, the whole held body and the ending, in one go. Nothing
    /// is sent earlier, so nothing of the body can reach a request the app follows to. Whether the app followed is read
    /// from `task.currentRequest` (its hop mark changes), as `stopLoading` may still be on its way.
    /// [CN] 交出重定向后，等待时间已过、传输已结束且应用没有跟随时，把重定向响应作为本请求的响应交付：重定向响应、完整的暂存
    /// 响应体和结束回调一次发完。在此之前不发送任何内容，因此重定向响应体不会混入应用跟随后的请求。应用是否已跟随，看
    /// `task.currentRequest`（其 hop 标记会变化），因为 `stopLoading` 可能还在路上。
    func settleRedirect() {
        guard redirectGraceOver, !clientNotified.value, !redirectRefused, let response = redirectResponse, let end = heldEnd else { return }
        if let current = task?.currentRequest,
           (URLProtocol.property(forKey: kCYLCurlHopMarkKey, in: current) as? Int ?? 0) != hopMark { return }
        redirectRefused = true
        heldEnd = nil
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if redirectBodyTooLarge {
            notifyEnd(succeed: false, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorDataLengthExceedsMaximum))
            return
        }
        if !heldRedirectBody.isEmpty { client?.urlProtocol(self, didLoad: heldRedirectBody) }
        heldRedirectBody = Data()
        notifyEnd(succeed: end.succeed, error: end.error)
    }

    /// [EN] The grace period ended (client thread). A timer that ran late, because the loader thread was busy, may be ahead
    /// of a `stopLoading` that is already queued: it waits one more period before it decides.
    /// [CN] 等待时间结束（客户端线程）。定时器因加载线程繁忙而迟到时，可能抢在已排队的 `stopLoading` 之前：再等一个周期才决定。
    private func redirectGraceEnded() {
        if !redirectGraceExtended, Date().timeIntervalSince(redirectHandedOverAt) > kCYLCurlRedirectDecisionGrace + 0.1 {
            redirectGraceExtended = true
            scheduleRedirectGrace()
            return
        }
        redirectGraceOver = true
        settleRedirect()
    }

    private func scheduleRedirectGrace() {
        perform(#selector(CYLCurlProtocol.invokeBlockOnClientThread(_:)),
                with: CYLCurlBox({ self.redirectGraceEnded() }),
                afterDelay: kCYLCurlRedirectDecisionGrace,
                inModes: clientRunLoopModes.isEmpty ? [RunLoop.Mode.default] : clientRunLoopModes.map { RunLoop.Mode($0) })
    }

    /// The number of hand-overs this request went through (0 for the first request).
    private var hopMark: Int { frozenRequest.flatMap { URLProtocol.property(forKey: kCYLCurlHopMarkKey, in: $0) as? Int } ?? 0 }

    /// [EN] The redirect cannot go on: the request ends with `error` (the transfer is stopped; the ending reports it).
    /// [CN] 重定向无法继续：请求以 `error` 结束（传输被中止，结束回调报告该错误）。
    func endRedirect(with error: NSError) {
        redirectFailure = error
        shouldCancel.value = true
        CYLCurlManager.shared?.wakeup()
    }

    /// [EN] Follows a redirect inside this protocol: a new hop loads the target and reports to the same client, so the URL
    /// loading system (and the app's redirect delegate) never sees the redirect.
    /// [CN] 在协议内部跟随重定向：新的一跳加载目标并向同一个 client 汇报，URL 加载系统（以及应用的重定向代理）看不到这次重定向。
    func followRedirect(_ next: URLRequest) {
        guard redirectDepth < kCYLCurlMaxFollowedRedirects else {
            return endRedirect(with: NSError(domain: NSURLErrorDomain, code: NSURLErrorHTTPTooManyRedirects))
        }
        handedOver.value = true  // at once: the body of the redirect response follows on this thread
        invokeOnClientThread {
            guard self.clientNotified.setIfNeeded() else { return }
            let hop = CYLCurlProtocol(request: next, cachedResponse: nil, client: CYLCurlHopClient(owner: self))
            hop.redirectDepth = self.redirectDepth + 1
            self.followedHop = hop
            hop.startLoading()
        }
    }

    /// [EN] Hands a redirect to the URL loading system, which follows it (`stopLoading`) or refuses it (no call).
    /// [CN] 把重定向交给 URL 加载系统：跟随则调用 `stopLoading`，拒绝则没有任何调用。
    func handOverRedirect(_ next: URLRequest, response: HTTPURLResponse) {
        // At once, on this thread: the body of the redirect response follows, and must find these set.
        handedOver.value = true
        awaitingApp.value = true
        // The request the app is asked about carries the next hop mark: `task.currentRequest` shows it once the app followed.
        let marked = (next as NSURLRequest).mutableCopy() as? NSMutableURLRequest
        marked.map { URLProtocol.setProperty(hopMark + 1, forKey: kCYLCurlHopMarkKey, in: $0) }
        let handedOn = (marked as URLRequest?) ?? next
        invokeOnClientThread {
            guard !self.clientNotified.value else { return }
            self.redirectResponse = response
            self.redirectHandedOverAt = Date()
            self.client?.urlProtocol(self, wasRedirectedTo: handedOn, redirectResponse: response)
            // No `stopLoading` within the grace period: the app refused (the URL loading system says nothing then).
            self.scheduleRedirectGrace()
        }
    }
}
