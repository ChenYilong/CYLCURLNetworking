// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlLogger.swift
//  CYLCurl
//
//  Created by xuyecan on 2025/5/23.
//

import Foundation

/// libcurl 引擎的 SDK 版本
public let kCYLCurlSDKVersion = "1.5.7"

// 日志级别枚举
@objc(CYLCurlLogLevel)
public enum CYLCurlLogLevel: Int {
    case off = 0      // 禁用所有日志
    case error = 1    // 仅错误信息
    case info = 2     // 信息和错误
    case debug = 3    // 调试信息和以上所有，包括libcurl输出
}

// 自定义日志处理器 Block 类型
public typealias CYLCurlLogHandlerBlock = (CYLCurlLogLevel, String, String) -> Void

@objc(CYLCurlLogger)
open class CYLCurlLogger: NSObject {

    private static let instance = CYLCurlLogger()

    private let lock = NSLock()
    // 默认日志级别设为ERROR，生产环境较为安全
    private var level: CYLCurlLogLevel = .error
    private var handler: CYLCurlLogHandlerBlock?

    // 获取共享实例
    @objc(sharedLogger)
    open class func shared() -> CYLCurlLogger {
        return instance
    }

    // 设置全局日志级别
    @objc(setLogLevel:)
    open class func setLogLevel(_ level: CYLCurlLogLevel) {
        instance.lock.lock()
        defer { instance.lock.unlock() }
        instance.level = level
    }

    // 获取当前日志级别
    @objc(currentLogLevel)
    open class func currentLogLevel() -> CYLCurlLogLevel {
        instance.lock.lock()
        defer { instance.lock.unlock() }
        return instance.level
    }

    // 设置自定义日志处理器
    @objc(setLogHandler:)
    open class func setLogHandler(_ handler: CYLCurlLogHandlerBlock?) {
        instance.lock.lock()
        defer { instance.lock.unlock() }
        instance.handler = handler
    }

    // 获取当前日志处理器
    @objc(currentLogHandler)
    open class func currentLogHandler() -> CYLCurlLogHandlerBlock? {
        instance.lock.lock()
        defer { instance.lock.unlock() }
        return instance.handler
    }
}

private func cylLog(_ level: CYLCurlLogLevel, _ component: String, _ message: () -> String) {
    // 检查是否需要记录此级别的日志
    if level.rawValue > CYLCurlLogger.currentLogLevel().rawValue {
        return
    }

    let text = message()

    if let held = Thread.current.threadDictionary[kCYLCurlHeldLogsKey] as? CYLCurlHeldLogs {
        held.lines.append((level, component, text))
        return
    }
    cylEmit(level, component, text)
}

private let kCYLCurlHeldLogsKey = "CYLCurlHeldLogs"
private final class CYLCurlHeldLogs: NSObject {
    var lines: [(CYLCurlLogLevel, String, String)] = []
}

extension CYLCurlLogger {
    /// [EN] Runs `work`, which takes a lock, and hands the log lines it makes to the handler only afterwards: the handler is
    /// the app's code and may call back into the engine. / [CN] 运行持锁的 `work`，其中的日志在之后才交给 App 的处理器。
    @_spi(CYLCURLNetworking) public static func holdingLogs<Value>(_ work: () throws -> Value) rethrows -> Value {
        let thread = Thread.current
        if thread.threadDictionary[kCYLCurlHeldLogsKey] != nil { return try work() }
        let held = CYLCurlHeldLogs()
        thread.threadDictionary[kCYLCurlHeldLogsKey] = held
        defer {
            thread.threadDictionary.removeObject(forKey: kCYLCurlHeldLogsKey)
            for line in held.lines { cylEmit(line.0, line.1, line.2) }
        }
        return try work()
    }
}

private func cylEmit(_ level: CYLCurlLogLevel, _ component: String, _ text: String) {
    // 检查是否有自定义日志处理器
    if let handler = CYLCurlLogger.currentLogHandler() {
        // 使用自定义处理器
        handler(level, component, text)
    } else {
        // 默认使用 NSLog 输出（向后兼容）
        // 生成时间戳
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let timestamp = formatter.string(from: Date())

        // 获取日志级别字符串
        let levelString: String
        switch level {
        case .off: levelString = "OFF"
        case .error: levelString = "ERROR"
        case .info: levelString = "INFO"
        case .debug: levelString = "DEBUG"
        @unknown default: levelString = "UNKNOWN"
        }

        // 输出格式化的日志消息
        NSLog("%@", "[\(timestamp)] [\(levelString)] [\(component)] \(text)")
    }
}

// 便捷的日志记录函数
func cylLogError(_ component: String, _ message: @autoclosure () -> String) {
    cylLog(.error, component, message)
}

func cylLogInfo(_ component: String, _ message: @autoclosure () -> String) {
    cylLog(.info, component, message)
}

func cylLogDebug(_ component: String, _ message: @autoclosure () -> String) {
    cylLog(.debug, component, message)
}
