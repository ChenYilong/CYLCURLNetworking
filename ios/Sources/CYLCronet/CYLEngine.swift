import Cronet
import Foundation

/// One Cronet engine. It is shut down once it has been replaced and its last request has ended.
final class CYLEngine {
    /// Every Cronet callback of this wrapper runs here, one at a time.
    static let queue = DispatchQueue(label: "com.chenyilong.cylcronet.callbacks")
    static let executor: Cronet_ExecutorPtr = Cronet_Executor_CreateWith { _, command in
        CYLEngine.queue.async {
            Cronet_Runnable_Run(command)
            Cronet_Runnable_Destroy(command)
        }
    }

    let handle: Cronet_EnginePtr
    private let lock = NSLock()
    private var active = 0
    private var retired = false

    init?(options: CYLCronetOptions, rules: String?) {
        let params = Cronet_EngineParams_Create()
        defer { Cronet_EngineParams_Destroy(params) }
        // A rejected call returns a result code instead of ending the process.
        Cronet_EngineParams_enable_check_result_set(params, false)
        Cronet_EngineParams_enable_quic_set(params, options.enableQuic)
        Cronet_EngineParams_enable_http2_set(params, options.enableHttp2)
        Cronet_EngineParams_enable_brotli_set(params, options.enableBrotli)
        Cronet_EngineParams_http_cache_mode_set(params, Cronet_EngineParams_HTTP_CACHE_MODE_DISABLED)
        let engine: Cronet_EnginePtr = Cronet_Engine_Create()
        // The C API sends exactly what it is given, so without this no User-Agent header would be sent.
        if let userAgent = options.userAgent, !userAgent.isEmpty {
            Cronet_EngineParams_user_agent_set(params, userAgent)
        } else {
            // The default of this build is only the version; Google's builds send "Cronet/<version>".
            Cronet_EngineParams_user_agent_set(params, "Cronet/" + String(cString: Cronet_Engine_GetDefaultUserAgent(engine)))
        }
        if let rules = rules, !rules.isEmpty {
            // The rules were checked character by character, so they need no JSON escaping.
            Cronet_EngineParams_experimental_options_set(
                params, "{\"HostResolverRules\":{\"host_resolver_rules\":\"\(rules)\"}}")
        }
        guard Cronet_Engine_StartWithParams(engine, params) == Cronet_RESULT_SUCCESS else {
            Cronet_Engine_Destroy(engine)
            return nil
        }
        handle = engine
    }

    var version: String { String(cString: Cronet_Engine_GetVersionString(handle)) }

    func acquire() {
        lock.lock()
        active += 1
        lock.unlock()
    }

    func release() {
        lock.lock()
        active -= 1
        let idle = retired && active == 0
        lock.unlock()
        if idle { shutDown() }
    }

    func retire() {
        lock.lock()
        retired = true
        let idle = active == 0
        lock.unlock()
        if idle { shutDown() }
    }

    private func shutDown() {
        // Not on the callback queue: the shutdown waits for Cronet's network thread.
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [self] in
            if Cronet_Engine_Shutdown(handle) == Cronet_RESULT_SUCCESS {
                Cronet_Engine_Destroy(handle)
            } else {
                shutDown()
            }
        }
    }
}
