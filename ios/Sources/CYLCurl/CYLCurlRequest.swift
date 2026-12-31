// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlRequest.swift
//  CYLCurl
//
//  What CYLCurlManager keeps and reports for a transfer.
//

import Foundation
import CYLCurlShim

// MARK: - CYLCurlMetricsData

final class CYLCurlMetricsData: @unchecked Sendable {
    // 时间指标 (秒)
    var nameLookupTime: Double = 0
    var connectTime: Double = 0
    var appConnectTime: Double = 0
    var preTransferTime: Double = 0
    var startTransferTime: Double = 0
    var totalTime: Double = 0

    // 连接信息
    var httpVersion: Int = 0
    var primaryIP: String?
    var primaryPort: Int = 0
    var localIP: String?
    var localPort: Int = 0
    var numConnects: Int = 0
    var usedProxy = false

    // 传输字节数
    var requestSize: Int = 0
    var headerSize: Int = 0
    var uploadBytes: Int64 = 0
    var downloadBytes: Int64 = 0

    // 重定向信息
    var redirectCount: Int = 0
    var effectiveURL: String?
}

let kCYLCurlErrorCodeKey = "CYLCurlErrorCodeKey"

// An error of the URL loading system, so that `URLError` code checks work; the libcurl code stays inside.
func wrappedError(code: Int, userInfo: [String: Any]) -> NSError {
    var wrapped = userInfo
    wrapped[NSUnderlyingErrorKey] = NSError(domain: "CYLCurlManager", code: code, userInfo: userInfo)
    return NSError(domain: NSURLErrorDomain, code: NSURLErrorUnknown, userInfo: wrapped)
}

/// The request body of a transfer, as far as the network thread has to act on it.
enum CYLCurlBodyState {
    case flowing
    /// Paused: the stream has nothing.
    case waiting
    /// Paused, and the stream has something again.
    case ready
    /// Paused for the whole idle time.
    case expired
}

// MARK: - CYLCurlRequest

/// The request body of a transfer, as the network thread sees it while it is paused.
struct CYLCurlUploadBody {
    /// A question only; `resume` says that the pause ends.
    let state: () -> CYLCurlBodyState
    let resume: () -> Void
    /// Whether an answer of the current hop has arrived.
    let answered: () -> Bool
    /// Back to the first byte; false when there is no body or it was not kept.
    let rewind: () -> Bool
    /// Whether libcurl has read the body to its end: the server may then have all of it.
    let readToEnd: () -> Bool
}

/// What the network thread asks the owner of a transfer.
struct CYLCurlTransferHooks {
    let isCancelled: () -> Bool
    /// The owner of the task cancelled it because its own timer ran out.
    var ownerTimedOut: () -> Bool = { false }
    var body: CYLCurlUploadBody?
    /// When header or body bytes last arrived.
    var lastHeard: () -> DispatchTime = { DispatchTime(uptimeNanoseconds: 1) }
    /// When the request began to load, without the time of the app's DNS resolver. The URL loading system's timer runs
    /// from before that, so the wait before `enqueue` counts as silence too.
    var started = DispatchTime.now()
}

final class CYLCurlRequest {
    let easy: UnsafeMutableRawPointer
    /// The request's URL, for what libcurl cannot name itself: it has no URL of its own for one it refused.
    let url: String
    /// The `timeoutInterval` of the request: how long the URL loading system waits before it cancels.
    let loaderTimeout: TimeInterval
    let enqueued = DispatchTime.now()
    /// The owner's timer had fired before the network thread took the request, so its time was not spent on a connection.
    var ownerTimedOutBeforeStart = false
    var sentAgain = false
    let isCancelled: () -> Bool
    /// The owner of the task cancelled it because its own timer ran out.
    let ownerTimedOut: () -> Bool
    let body: CYLCurlUploadBody?
    /// When header or body bytes last arrived.
    let lastHeard: () -> DispatchTime
    let started: DispatchTime
    let completion: CYLCurlManager.Completion

    init(easy: UnsafeMutableRawPointer, url: String, loaderTimeout: TimeInterval, hooks: CYLCurlTransferHooks,
         completion: @escaping CYLCurlManager.Completion) {
        self.easy = easy
        self.isCancelled = hooks.isCancelled
        self.ownerTimedOut = hooks.ownerTimedOut
        self.body = hooks.body
        self.lastHeard = hooks.lastHeard
        self.started = hooks.started
        // It goes into the log and the error, and libcurl never names a password there either.
        self.loaderTimeout = loaderTimeout
        self.url = url.replacingOccurrences(of: "^([A-Za-z][A-Za-z0-9+.-]*://)[^/?#]*@", with: "$1", options: .regularExpression)
        self.completion = completion
    }
}
