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

final class CYLCurlManager: @unchecked Sendable {

    typealias Completion = (Bool, NSError?, CYLCurlMetricsData?) -> Void

    /// nil 表示 libcurl 初始化失败
    static let shared: CYLCurlManager? = CYLCurlManager()

    let multiHandle: UnsafeMutableRawPointer
    private let shareHandle: UnsafeMutableRawPointer
    let condition = NSCondition()
    var requestsByHandle: [UnsafeMutableRawPointer: CYLCurlRequest] = [:]
    private var pendingAddQueue: [CYLCurlRequest] = []
    /// Set from any thread, applied by the network thread (both under `condition`).
    private var requestedMaxConcurrentStreams: Int?
    private var networkDidChange = false  // under `condition`
    private let pathMonitor = NWPathMonitor()
    private var lastPath: String?  // the monitor's queue only
    var acceptedMaxConcurrentStreams = 32
    var droppedConnections: Set<curl_off_t> = []  // network thread only
    var bodyWaitMs: Int32 = 1  // network thread only: how long to wait before looking at a paused body again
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
