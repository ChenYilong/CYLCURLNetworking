// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProxySetting.swift
//  CYLCurl
//
//  Created by Claude Code on 2025/10/30.
//

import Foundation
import CFNetwork
import notify

// 仅负责代理逻辑的线程安全与系统通知监听
enum CYLCurlProxySetting {

    private static let proxyQueue = DispatchQueue(label: "com.alicloud.cylcurl.proxyQueue")
    // 以下状态只在 proxyQueue 上访问
    nonisolated(unsafe) private static var cachedProxySettings: NSDictionary?
    nonisolated(unsafe) private static var manualProxyEnabled = false
    nonisolated(unsafe) private static var proxyNotifyToken: Int32 = 0
    nonisolated(unsafe) private static var pendingUpdate: DispatchWorkItem?
    private static let debounceInterval: TimeInterval = 0.8

    // 一次性初始化与监听启动
    private static let setup: Void = {
        startProxyObservation()
        updateProxySettingsAsyncInQueue()
    }()

    static func activate() {
        _ = setup
    }

    /// 设置手动代理串；非空且非空串视为启用手动代理
    /// 仅影响系统代理监听与缓存，不持久化配置
    static func setManualProxyServer(_ proxyServerURL: String?) {
        activate()
        let manualEnabled = !(proxyServerURL ?? "").isEmpty
        proxyQueue.sync {
            manualProxyEnabled = manualEnabled
            if manualEnabled {
                cachedProxySettings = nil
                // 主动取消未执行的去抖更新，避免在切到手动代理后仍触发系统代理更新
                pendingUpdate?.cancel()
                pendingUpdate = nil
            }
        }

        if manualEnabled {
            stopProxyObservation()
            cylLogInfo("EC-Proxy", "Manual proxy enabled: \(proxyServerURL ?? "")")
        } else {
            startProxyObservation()
            updateProxySettingsAsyncInQueue()
            cylLogInfo("EC-Proxy", "Manual proxy disabled, will use system settings")
        }
    }

    /// Whether the system settings name a proxy that `proxyServer(for:)` can choose.
    static var hasSystemProxy: Bool {
        activate()
        let settings = proxyQueue.sync { cachedProxySettings }
        return ["HTTPEnable", "HTTPSEnable", "SOCKSEnable"].contains { (settings?[$0] as? NSNumber)?.boolValue == true }
    }

    /// For tests: stands for the system settings until the network changes again.
    static func useSystemSettingsForTests(_ settings: [String: Any]?) {
        activate()
        proxyQueue.sync { cachedProxySettings = settings as NSDictionary? }
    }

    /// 基于缓存的系统代理为目标 URL 计算代理串
    /// 返回格式：scheme://host:port；无可用代理时返回 nil
    static func proxyServer(for url: URL?) -> String? {
        activate()
        guard let url else { return nil }

        guard let proxySettings = proxyQueue.sync(execute: { cachedProxySettings }) else { return nil }

        let proxies = CFNetworkCopyProxiesForURL(url as CFURL, proxySettings as CFDictionary)
            .takeRetainedValue() as NSArray

        var proxyInfo: NSDictionary?
        for case let candidate as NSDictionary in proxies {
            let candidateType = candidate[kCFProxyTypeKey as String] as? String
            if candidateType == (kCFProxyTypeNone as String) {
                continue
            }
            if candidateType == (kCFProxyTypeHTTP as String) ||
                candidateType == (kCFProxyTypeHTTPS as String) ||
                candidateType == (kCFProxyTypeSOCKS as String) {
                proxyInfo = candidate
                break
            }
        }
        guard let proxyInfo else { return nil }

        let type = proxyInfo[kCFProxyTypeKey as String] as? String
        guard var host = proxyInfo[kCFProxyHostNameKey as String] as? String, !host.isEmpty,
              let port = proxyInfo[kCFProxyPortNumberKey as String] as? NSNumber else {
            return nil
        }
        // IPv6字面量需要使用方括号包裹，避免与端口分隔符":"冲突
        if host.contains(":"), !host.hasPrefix("["), !host.hasSuffix("]") {
            host = "[\(host)]"
        }

        // 非显式支持的类型不返回
        var scheme = "http"
        if type == (kCFProxyTypeSOCKS as String) {
            scheme = "socks5"
        } else if type != (kCFProxyTypeHTTP as String) && type != (kCFProxyTypeHTTPS as String) {
            return nil
        }

        return "\(scheme)://\(host):\(port.stringValue)"
    }

    // MARK: - Internal

    // 使用 Darwin 通知监听系统网络配置变化，避免轮询
    private static func startProxyObservation() {
        DispatchQueue.main.async {
            let (manualEnabled, existingToken) = proxyQueue.sync { (manualProxyEnabled, proxyNotifyToken) }
            if manualEnabled {
                return
            }
            if existingToken != 0 {
                return
            }

            var token: Int32 = 0
            let status = notify_register_dispatch("com.apple.system.config.network_change",
                                                  &token,
                                                  DispatchQueue.main) { _ in
                scheduleProxyUpdate()
            }
            proxyQueue.sync {
                proxyNotifyToken = (status == NOTIFY_STATUS_OK) ? token : 0
            }
        }
    }

    // 蜂窝/网络切换可能在短时间触发多次；
    // 使用可取消的 pending block 去抖：新事件到来时取消旧计划并重排队。
    private static func scheduleProxyUpdate() {
        proxyQueue.async {
            if manualProxyEnabled {
                return
            }
            // 取消上一轮未执行的更新
            pendingUpdate?.cancel()
            // 创建新的可取消任务并按延迟入队
            let block = DispatchWorkItem { updateProxySettingsLocked() }
            pendingUpdate = block
            proxyQueue.asyncAfter(deadline: .now() + debounceInterval, execute: block)
        }
    }

    private static func stopProxyObservation() {
        DispatchQueue.main.async {
            let token: Int32 = proxyQueue.sync {
                let token = proxyNotifyToken
                proxyNotifyToken = 0
                return token
            }
            if token != 0 {
                notify_cancel(token)
            }
            // 取消未执行的 pending 更新，避免停止后仍触发
            proxyQueue.sync {
                pendingUpdate?.cancel()
                pendingUpdate = nil
            }
        }
    }

    private static func updateProxySettingsAsyncInQueue() {
        proxyQueue.async { updateProxySettingsLocked() }
    }

    // 要求在 proxyQueue 上调用，避免回调与更新之间的互锁
    private static func updateProxySettingsLocked() {
        if manualProxyEnabled {
            return
        }

        // The log handler is the app's code and may call the engine, which reads the settings on this queue.
        DispatchQueue.global().async { cylLogInfo("EC-Proxy", "Try to update proxy config.") }

        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() else {
            cachedProxySettings = nil
            return
        }

        let proxyDict = settings as NSDictionary
        if proxyDict.count == 0 {
            cachedProxySettings = nil
            return
        }

        cachedProxySettings = proxyDict.copy() as? NSDictionary
    }
}
