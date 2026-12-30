// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from
// Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlProtocol+IdleTimeout.swift
//  CYLCurl
//
//  The idle timeout of a request, and the pointer given to libcurl.
//

import Foundation
import CYLCurlShim

extension CYLCurlProtocol {
    // 把 timeoutInterval 归一化成 libcurl 可安全使用的空闲超时秒数，返回 0 表示不设置空闲超时。
    // timeoutInterval 是业务可任意赋值的 double，实践中出现过 INFINITY（用来表达"不限超时"）。
    // 直接强转成 long 会饱和成 LONG_MAX，libcurl 换算毫秒时溢出为负值，请求会被误判为超时。
    func idleTimeoutSeconds(for timeoutInterval: TimeInterval) -> Int {
        if timeoutInterval.isNaN || timeoutInterval <= 0 {
            cylLogInfo("EC-Timeout", String(format: "Request timeout interval %.1f is unusable, idle timeout disabled for URL: %@",
                                            timeoutInterval, frozenURLString))
            return 0
        }

        // 不足 1 秒的取值向上取整，避免被截断成 0 而静默失去超时保护
        let seconds = ceil(timeoutInterval)
        if seconds > Double(kCYLCurlMaxIdleTimeoutSeconds) {
            cylLogInfo("EC-Timeout", String(format: "Request timeout interval %.1f exceeds supported maximum, clamped to %ld seconds for URL: %@",
                                            timeoutInterval, kCYLCurlMaxIdleTimeoutSeconds, frozenURLString))
            return kCYLCurlMaxIdleTimeoutSeconds
        }

        return Int(seconds)
    }

    var opaqueSelf: UnsafeMutableRawPointer {
        return Unmanaged.passUnretained(self).toOpaque()
    }
}
