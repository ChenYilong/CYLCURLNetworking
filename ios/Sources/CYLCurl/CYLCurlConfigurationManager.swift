// Modified from EMASCurl (Copyright (c) 2009-present Alibaba Cloud, Apache-2.0): renamed EMAS to CYL, ported from Objective-C to Swift. See LICENSE-EMASCurl.
//
//  CYLCurlConfigurationManager.swift
//  CYLCurl
//
//  Created by CYLCurl on 2025/01/02.
//

import Foundation

/// 管理CYLCurlConfiguration实例的管理器类
/// 通过唯一标识符存储和检索配置
final class CYLCurlConfigurationManager: CustomStringConvertible, @unchecked Sendable {

    static let shared = CYLCurlConfigurationManager()

    private var configurations: [String: CYLCurlConfiguration] = [:]
    private var storedDefaultConfiguration = CYLCurlConfiguration.defaultConfiguration()
    // One plain lock, held only for a read or an assignment: nothing is called while it is held (no log handler, no callback,
    // no other lock), so no thread ever waits for another thread to finish a write, and a setter has taken effect when it
    // returns. (A concurrent queue with async barriers needed a free worker thread for each write; when every worker was
    // blocked on a lock whose holder was reading here, nothing ever ran.)
    private let lock = NSLock()

    private func locked<Value>(_ work: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return work()
    }

    // No log line in here: the app's handler may call the engine, which would wait for this very initializer.
    private init() {}

    // MARK: - Configuration Management

    func setConfiguration(_ configuration: CYLCurlConfiguration, forID configID: String) {
        locked { configurations[configID] = configuration }
        cylLogDebug("EC-ConfigManager", "Stored configuration for ID: \(configID)")
    }

    func configuration(forID configID: String) -> CYLCurlConfiguration? {
        let config = locked { configurations[configID] }
        if config == nil {
            cylLogDebug("EC-ConfigManager", "Configuration not found for ID: \(configID)")
        }
        return config
    }

    func removeConfiguration(forID configID: String) {
        locked { _ = configurations.removeValue(forKey: configID) }
        cylLogDebug("EC-ConfigManager", "Removed configuration for ID: \(configID)")
    }

    func removeAllConfigurations() {
        locked { configurations.removeAll() }
        cylLogInfo("EC-ConfigManager", "Removed all configurations")
    }

    func allConfigurationIDs() -> [String] {
        return locked { Array(configurations.keys) }
    }

    // MARK: - Default Configuration

    /// 当找不到特定配置时使用的默认配置
    var defaultConfiguration: CYLCurlConfiguration {
        get { locked { storedDefaultConfiguration } }
        set {
            locked { storedDefaultConfiguration = newValue }
            cylLogInfo("EC-ConfigManager", "Updated default configuration")
        }
    }

    /// [EN] Changes the default configuration the only way a published one may change: copy, change the copy, replace the
    /// default, all under the lock. The object a request or a session holds is never changed under it, so it can be read
    /// from any thread, and two setters never lose each other's change. `change` runs under the lock: it must only assign
    /// to the copy it is given.
    /// [CN] 以已发布配置唯一允许的方式修改默认配置：复制、修改副本、替换默认配置，全部在锁内完成。请求或会话持有的对象
    /// 不会被就地修改，因此可在任意线程读取，两个 setter 也不会互相覆盖。`change` 在锁内执行，只能给传入的副本赋值。
    func updateDefault(_ change: (CYLCurlConfiguration) -> Void) {
        locked {
            let changed = (storedDefaultConfiguration.copy(with: nil) as? CYLCurlConfiguration) ?? storedDefaultConfiguration
            change(changed)
            storedDefaultConfiguration = changed
        }
        // After the lock was released: a log handler of the app may read the configuration.
        cylLogInfo("EC-ConfigManager", "Updated default configuration")
    }

    // MARK: - Debug

    var description: String {
        let count = locked { configurations.count }
        return "<CYLCurlConfigurationManager: \(Unmanaged.passUnretained(self).toOpaque()), configurations=\(count)>"
    }
}
