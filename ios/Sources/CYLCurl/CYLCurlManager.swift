// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlManager.swift
//  CYLCurl
//
//  Created by xuyecan on 2024/12/9.
//

import Foundation
import Network
import CYLCurlShim

// MARK: - Share Handle Locking

// 为 share handle 提供线程安全的锁机制。全局变量只初始化一次，地址保持不变。
private let shareMutexes: UnsafeMutablePointer<pthread_mutex_t> = {
    let count = Int(CURL_LOCK_DATA_LAST.rawValue)
    let mutexes = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: count)
    for i in 0..<count {
        pthread_mutex_init(mutexes + i, nil)
    }
    return mutexes
}()

private func shareLockCallback(handle _: UnsafeMutableRawPointer?, data: curl_lock_data,
                               access _: curl_lock_access, userptr _: UnsafeMutableRawPointer?) {
    pthread_mutex_lock(shareMutexes + Int(data.rawValue))
}

private func shareUnlockCallback(handle _: UnsafeMutableRawPointer?, data: curl_lock_data,
                                 userptr _: UnsafeMutableRawPointer?) {
    pthread_mutex_unlock(shareMutexes + Int(data.rawValue))
}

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

private let kCYLCurlErrorCodeKey = "CYLCurlErrorCodeKey"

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

// An error of the URL loading system, so that `URLError` code checks work; the libcurl code stays inside.
private func wrappedError(code: Int, userInfo: [String: Any]) -> NSError {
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

private final class CYLCurlRequest {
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

final class CYLCurlManager: @unchecked Sendable {

    typealias Completion = (Bool, NSError?, CYLCurlMetricsData?) -> Void

    /// nil 表示 libcurl 初始化失败
    static let shared: CYLCurlManager? = CYLCurlManager()

    private let multiHandle: UnsafeMutableRawPointer
    private let shareHandle: UnsafeMutableRawPointer
    private let condition = NSCondition()
    private var requestsByHandle: [UnsafeMutableRawPointer: CYLCurlRequest] = [:]
    private var pendingAddQueue: [CYLCurlRequest] = []
    /// Set from any thread, applied by the network thread (both under `condition`).
    private var requestedMaxConcurrentStreams: Int?
    private var networkDidChange = false  // under `condition`
    private let pathMonitor = NWPathMonitor()
    private var lastPath: String?  // the monitor's queue only
    private var acceptedMaxConcurrentStreams = 32
    /// The stream limit libcurl accepted last (for tests).
    var appliedMaxConcurrentStreams: Int {
        condition.lock()
        defer { condition.unlock() }
        return acceptedMaxConcurrentStreams
    }

    // No log line is written in here: the app's handler may call the engine, which would wait for this very initializer
    // and end the app. A failure is reported from another thread.
    private static func report(_ failure: String) {
        DispatchQueue.global().async { cylLogError("EC-Manager", failure) }
    }

    private init?() {
        curl_global_init(Int(CURL_GLOBAL_ALL))

        guard let multi = curl_multi_init() else {
            Self.report("Failed to initialize curl multi handle")
            return nil
        }
        multiHandle = multi

        // 限制单连接的最大并发 stream 数
        cylcurl_multi_setopt_long(multi, CURLMOPT_MAX_CONCURRENT_STREAMS, 32)
        // libcurl 8.24.0 shares 20 resolver threads among all lookups. A request that has to look a name up uses two,
        // and a hanging lookup keeps its thread until getaddrinfo returns, also after its request is cancelled: ten
        // such requests, even to one host, would stop every other host from resolving. With 64 it takes 32.
        cylcurl_multi_setopt_long(multi, CURLMOPT_RESOLVE_THREADS_MAX, 64)

        // Connections kept in the pool; the number counts the busy ones too. Without it libcurl 8.24.0 keeps two per
        // running transfer and closes others that were idle for a second, so an app that asks three hosts in turn connects
        // anew each time. A limit that follows the running transfers (32 more than those) still closed connections when
        // many finished together, because libcurl checks it each time one turns idle.
        cylcurl_multi_setopt_long(multi, CURLMOPT_MAXCONNECTS, 128)

        // cookie手动管理，所以这里不共享
        // 如果有需求，需要做实例隔离，整个架构要重新设计
        guard let share = curl_share_init() else {
            Self.report("Failed to initialize curl share handle")
            curl_multi_cleanup(multi)
            return nil
        }
        shareHandle = share

        // 配置 share handle 的锁回调，确保多线程安全访问共享数据
        _ = shareMutexes
        cylcurl_share_setopt_lock_function(share, CURLSHOPT_LOCKFUNC, shareLockCallback)
        cylcurl_share_setopt_unlock_function(share, CURLSHOPT_UNLOCKFUNC, shareUnlockCallback)

        // Connections stay the multi handle's own, which all requests run on: the share handle would put them where
        // CURLMOPT_NETWORK_CHANGED does not reach (see `dropPooledConnections`).
        cylcurl_share_setopt_data(share, CURLSHOPT_SHARE, CURL_LOCK_DATA_DNS)
        cylcurl_share_setopt_data(share, CURLSHOPT_SHARE, CURL_LOCK_DATA_SSL_SESSION)

        let networkThread = Thread { self.networkThreadEntry() }
        networkThread.qualityOfService = .userInitiated
        networkThread.start()
        // Wi-Fi to mobile data leaves connections that answer nobody: they are not handed out again.
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let now = Self.networkSignature(status: "\(path.status)", interfaces: path.availableInterfaces.map(\.name),
                                            gateways: "\(path.gateways)",
                                            traits: [path.supportsIPv4, path.supportsIPv6, path.isExpensive])
            if let lastPath, lastPath != now { networkChanged() }
            lastPath = now
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.cylcurl.pathMonitor", qos: .utility))
    }

    func enqueue(easyHandle: UnsafeMutableRawPointer, url: String, loaderTimeout: TimeInterval = 0, hooks: CYLCurlTransferHooks,
                 completion: @escaping Completion) {
        cylcurl_easy_setopt_pointer(easyHandle, CURLOPT_SHARE, shareHandle)

        let request = CYLCurlRequest(easy: easyHandle, url: url, loaderTimeout: loaderTimeout, hooks: hooks, completion: completion)

        condition.lock()
        pendingAddQueue.append(request)
        let pending = pendingAddQueue.count
        condition.signal()
        condition.unlock()
        // The log handler is the app's code: never called while `condition` is held.
        cylLogDebug("EC-Manager", "Enqueued new easy handle (pending queue: \(pending))")

        curl_multi_wakeup(multiHandle)
    }

    /// What of a network path tells one network from another: a second Wi-Fi or a VPN can keep the gateways.
    static func networkSignature(status: String, interfaces: [String], gateways: String, traits: [Bool]) -> String {
        "\(status) \(interfaces.joined(separator: ",")) \(gateways) \(traits)"
    }

    /// The device's network path changed: running transfers go on, the next ones take new connections.
    func networkChanged() {
        condition.lock()
        networkDidChange = true
        condition.signal()
        condition.unlock()
        curl_multi_wakeup(multiHandle)
    }

    // MARK: - Thread Entry and Main Loop

    private func networkThreadEntry() {
        cylLogInfo("EC-Manager", "Network thread started")

        // 全局复用同一个manager，不会释放，因此不会退出循环
        while true {
            // 单轮循环创建独立的 autorelease 池，避免常驻线程的自动释放对象累积
            autoreleasepool {
                // `condition` guards only what other threads hand over. Everything else, logging included, runs outside
                // it, so `enqueue`, `wakeup` and the setters never wait for libcurl or for the app's log handler.
                if requestsByHandle.isEmpty {
                    cylLogDebug("EC-Manager", "No running requests, waiting for new work")
                }

                condition.lock()
                if requestsByHandle.isEmpty && pendingAddQueue.isEmpty && requestedMaxConcurrentStreams == nil && !networkDidChange {
                    // 为避免"高QoS线程等待低QoS线程"导致的优先级反转告警，这里在进入阻塞等待前临时降低QoS；
                    // 被唤醒后立刻恢复到较高QoS以尽快处理请求。
                    pthread_set_qos_class_self_np(QOS_CLASS_UTILITY, 0)
                    condition.wait()
                    pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0)
                }
                let added = pendingAddQueue
                pendingAddQueue.removeAll()
                let maxStreams = requestedMaxConcurrentStreams
                requestedMaxConcurrentStreams = nil
                let changed = networkDidChange
                networkDidChange = false
                condition.unlock()

                // requestsByHandle and the multi handle belong to this thread alone. A hanging lookup does not hold up
                // these calls: libcurl runs lookups on the multi handle's own resolver threads.
                if let maxStreams { applyMaxConcurrentStreams(maxStreams) }
                // Before the new ones are added: a request that follows a timeout must not be handed the pool it left.
                endCancelledTransfers()
                if changed { dropPooledConnections() }
                addRequests(added)
                resumePausedBodies()
                processCurlMessages()

                if !requestsByHandle.isEmpty {
                    var timeoutMs = -1
                    let timeoutCode = curl_multi_timeout(multiHandle, &timeoutMs)
                    if timeoutCode != CURLM_OK {
                        cylLogError("EC-Manager", "curl_multi_timeout failed: \(String(cString: curl_multi_strerror(timeoutCode)))")
                        timeoutMs = 1000
                    }

                    let waitMs: Int32
                    if timeoutMs < 0 {
                        waitMs = 1000
                    } else if timeoutMs == 0 {
                        waitMs = 0
                    } else {
                        waitMs = Int32(min(timeoutMs, 1000))
                    }

                    // Nothing tells this thread that a paused body stream has bytes again, so it looks.
                    let pausedNow = requestsByHandle.values.contains { ($0.body?.state() ?? .flowing) != .flowing }
                    var numfds: Int32 = 0
                    // A producer usually refills at once; one that is silent is looked at ever more rarely.
                    let bodyWait = bodyWaitMs
                    bodyWaitMs = pausedNow ? min(bodyWait * 2, 20) : 1
                    let result = curl_multi_poll(multiHandle, nil, 0, pausedNow ? min(waitMs, bodyWait) : waitMs, &numfds)
                    if result != CURLM_OK {
                        cylLogError("EC-Manager", "curl_multi_poll failed: \(String(cString: curl_multi_strerror(result)))")
                    }
                }
            }
        }
    }

    private var droppedConnections: Set<curl_off_t> = []  // network thread only

    // A connection can die without a reset (Wi-Fi to mobile data, a NAT that drops the flow), and libcurl 8.24.0 keeps a
    // multiplexed one in the pool after a transfer on it ended early: the next request would take it and time out too.
    // Running transfers go on; only idle connections are closed and busy ones are not handed out again. The DNS cache is
    // left alone: clearing it would remove the permanent entries of host mappings from under running requests.
    private func dropPooledConnections() {
        cylcurl_multi_setopt_long(multiHandle, CURLMOPT_NETWORK_CHANGED, Int(CURLMNWC_CLEAR_CONNS))
    }

    // libcurl refuses curl_multi_setopt while another multi call runs, so only this thread makes it.
    private func applyMaxConcurrentStreams(_ maxStreams: Int) {
        let result = cylcurl_multi_setopt_long(multiHandle, CURLMOPT_MAX_CONCURRENT_STREAMS, maxStreams)
        if result == CURLM_OK {
            condition.lock()
            acceptedMaxConcurrentStreams = maxStreams
            condition.unlock()
            cylLogInfo("EC-Manager", "Set max concurrent streams per connection to \(maxStreams)")
        } else {
            cylLogError("EC-Manager", "Failed to set max concurrent streams: \(String(cString: curl_multi_strerror(result)))")
        }
    }

    private func addRequests(_ requests: [CYLCurlRequest]) {
        for request in requests {
            request.ownerTimedOutBeforeStart = request.ownerTimedOut()
            let addResult = curl_multi_add_handle(multiHandle, request.easy)
            if addResult != CURLM_OK {
                let message = String(cString: curl_multi_strerror(addResult))
                cylLogError("EC-Manager", "Failed to add easy handle: \(message)")

                let error = wrappedError(code: Int(addResult.rawValue), userInfo: [NSLocalizedDescriptionKey: message])

                curl_easy_cleanup(request.easy)

                let completion = request.completion
                DispatchQueue.global(qos: .default).async {
                    completion(false, error, nil)
                }
                continue
            }

            requestsByHandle[request.easy] = request
            cylLogDebug("EC-Manager", "Easy handle added to multi handle successfully (total running: \(requestsByHandle.count))")
        }
    }

    private func processCurlMessages() {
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

    private var bodyWaitMs: Int32 = 1  // network thread only: how long to wait before looking at a paused body again

    private func resumePausedBodies() {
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
    private func endCancelledTransfers() {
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

    /// 唤醒 multi 事件循环，常用于取消请求后尽快进入回调
    func wakeup() {
        // 唤醒等待，促使尽快进入 perform/回调。无需持锁即可安全调用。
        curl_multi_wakeup(multiHandle)
        // 同时signal条件量，确保线程从 wait 中返回
        condition.lock()
        condition.signal()
        condition.unlock()
    }

    /// 设置单连接最大并发流数，默认 32
    func setMaxConcurrentStreamsPerConnection(_ maxStreams: Int) {
        condition.lock()
        requestedMaxConcurrentStreams = maxStreams < 1 ? 32 : maxStreams
        condition.signal()
        condition.unlock()
        curl_multi_wakeup(multiHandle)
    }
}
