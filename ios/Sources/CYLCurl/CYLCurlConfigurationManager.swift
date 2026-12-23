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
    private let queue = DispatchQueue(label: "com.emas.curl.config.manager", attributes: .concurrent)

    private init() {
        cylLogInfo("EC-ConfigManager", "Configuration manager initialized")
    }

    // MARK: - Configuration Management

    func setConfiguration(_ configuration: CYLCurlConfiguration, forID configID: String) {
        queue.async(flags: .barrier) {
            self.configurations[configID] = configuration
            cylLogDebug("EC-ConfigManager", "Stored configuration for ID: \(configID)")
        }
    }

    func configuration(forID configID: String) -> CYLCurlConfiguration? {
        let config = queue.sync { configurations[configID] }
        if config == nil {
            cylLogDebug("EC-ConfigManager", "Configuration not found for ID: \(configID)")
        }
        return config
    }

    func removeConfiguration(forID configID: String) {
        queue.async(flags: .barrier) {
            self.configurations.removeValue(forKey: configID)
            cylLogDebug("EC-ConfigManager", "Removed configuration for ID: \(configID)")
        }
    }

    func removeAllConfigurations() {
        queue.async(flags: .barrier) {
            self.configurations.removeAll()
            cylLogInfo("EC-ConfigManager", "Removed all configurations")
        }
    }

    func allConfigurationIDs() -> [String] {
        return queue.sync { Array(configurations.keys) }
    }

    // MARK: - Default Configuration

    /// 当找不到特定配置时使用的默认配置
    var defaultConfiguration: CYLCurlConfiguration {
        get { queue.sync { storedDefaultConfiguration } }
        set {
            queue.async(flags: .barrier) { self.storedDefaultConfiguration = newValue }
            // After the barrier work: a log handler of the app may read the configuration, which waits for the queue.
            cylLogInfo("EC-ConfigManager", "Updated default configuration")
        }
    }

    /// [EN] Changes the default configuration the only way a published one may change: copy, change the copy, replace the
    /// default, all under one barrier. The object a request or a session holds is never changed under it, so it can be read
    /// from any thread, and two setters never lose each other's change.
    /// [CN] 以已发布配置唯一允许的方式修改默认配置：复制、修改副本、替换默认配置，全部在同一个 barrier 内。请求或会话持有的对象
    /// 不会被就地修改，因此可在任意线程读取，两个 setter 也不会互相覆盖。
    func updateDefault(_ change: (CYLCurlConfiguration) -> Void) {
        queue.sync(flags: .barrier) {
            let changed = (storedDefaultConfiguration.copy(with: nil) as? CYLCurlConfiguration) ?? storedDefaultConfiguration
            change(changed)
            storedDefaultConfiguration = changed
        }
        // After the barrier block: a log handler of the app may read the configuration, which needs the queue.
        cylLogInfo("EC-ConfigManager", "Updated default configuration")
    }

    // MARK: - Debug

    var description: String {
        let count = queue.sync { configurations.count }
        return "<CYLCurlConfigurationManager: \(Unmanaged.passUnretained(self).toOpaque()), configurations=\(count)>"
    }
}
