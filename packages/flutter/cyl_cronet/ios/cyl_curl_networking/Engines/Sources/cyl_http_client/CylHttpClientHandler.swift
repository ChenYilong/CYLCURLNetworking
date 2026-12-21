// UNVERIFIED (not compiled): the `cyl_http_client` channel of CylHttpClient (lib/cyl_http_client.dart) on iOS.
// Not part of Package.swift; copy Package.engines.swift over it to enable it
// (CylCronetPlugin.register then calls `CylHttpClientHandler.register(with:)`, see docs/Usage-Flutter.md).
//
// iOS limits (CYLNetworkEngine.data(for:) returns only the body and the status code):
//  - the engine is the package trait (libcurl or Cronet), not a runtime choice: "okhttp" and the other engine fail with `unsupported`;
//  - the response has no headers, no final URL and no protocol; `headers` is empty and `url` is the request URL;
//  - cancel() takes effect when the engine returns (the engine API has no abort); the call then fails with `canceled`.
import CYLNetworkEngine
import Flutter
import Foundation

public final class CylHttpClientHandler: NSObject {
    private final class Resolver: CYLNetworkDNSResolving {
        let mappings: [String: String]
        init(_ mappings: [String: String]) { self.mappings = mappings }
        func resolve(domain: String) -> [String]? { mappings[domain.lowercased()].map { [$0] } }
    }

    private let lock = NSLock()
    private var clients: Set<Int> = []
    private var running: Set<Int> = []
    private var canceled: Set<Int> = []
    private var nextClient = 1

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "cyl_http_client", binaryMessenger: registrar.messenger())
        let handler = CylHttpClientHandler()
        channel.setMethodCallHandler(handler.handle)
        handlers.append(handler) // keep it alive with the engine
    }

    private static var handlers: [CylHttpClientHandler] = []

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "newClient": newClient(args, result)
        case "execute": execute(args, result)
        case "cancel":
            let id = args["callId"] as? Int ?? 0
            lock.lock(); if running.contains(id) { canceled.insert(id) }; lock.unlock()
            result(nil)
        case "closeClient":
            lock.lock(); clients.remove(args["clientId"] as? Int ?? 0); lock.unlock()
            result(nil)
        default: result(FlutterMethodNotImplemented)
        }
    }

    private func newClient(_ config: [String: Any], _ result: @escaping FlutterResult) {
        let engine = config["engine"] as? String ?? "default"
        let current = CYLNetworkEngine.name.lowercased() // "libcurl" or "cronet"
        guard engine == "default" || engine == current else {
            result(FlutterError(code: "unsupported", message: "this build has the \(current) engine only; the engine is chosen by the Swift package trait", details: nil))
            return
        }
        let mappings = (config["hostMappings"] as? [String: String] ?? [:]).reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        configuration.dnsResolver = Resolver(mappings)
        configuration.isBuiltInRedirectionEnabled = config["followRedirects"] as? Bool ?? true
        if let ms = config["connectTimeoutMs"] as? Int, ms > 0, current == "libcurl" { configuration.connectTimeoutInterval = Double(ms) / 1000 }
        do {
            try CYLNetworkEngine.current.configure(configuration) // Cronet: throws alreadyStarted after the first start
        } catch {
            result(FlutterError(code: "unsupported", message: "\(error)", details: nil))
            return
        }
        lock.lock(); defer { lock.unlock() }
        let id = nextClient; nextClient += 1
        clients.insert(id)
        result(id)
    }

    private func execute(_ args: [String: Any], _ result: @escaping FlutterResult) {
        let clientId = args["clientId"] as? Int ?? 0
        let callId = args["callId"] as? Int ?? 0
        lock.lock(); let known = clients.contains(clientId); lock.unlock()
        guard known else { result(FlutterError(code: "not_started", message: "unknown client \(clientId)", details: nil)); return }
        guard let url = args["url"] as? String, let target = URL(string: url) else {
            result(FlutterError(code: "invalid_argument", message: "bad url", details: nil)); return
        }
        var request = URLRequest(url: target)
        request.httpMethod = args["method"] as? String ?? "GET"
        for pair in args["headers"] as? [[String]] ?? [] where pair.count == 2 { request.addValue(pair[1], forHTTPHeaderField: pair[0]) }
        if let body = args["body"] as? FlutterStandardTypedData { request.httpBody = body.data }
        lock.lock(); running.insert(callId); lock.unlock()
        CYLNetworkEngine.data(for: request) { [weak self] data, status, error in
            guard let self else { return }
            self.lock.lock()
            self.running.remove(callId)
            let wasCanceled = self.canceled.remove(callId) != nil
            self.lock.unlock()
            DispatchQueue.main.async {
                if wasCanceled { result(FlutterError(code: "canceled", message: "canceled", details: nil)); return }
                if let error { result(FlutterError(code: "network", message: error.localizedDescription, details: nil)); return }
                result([
                    "code": status, "message": HTTPURLResponse.localizedString(forStatusCode: status),
                    "url": url, "protocol": "", "engine": CYLNetworkEngine.name,
                    "headers": [[String]](), "body": FlutterStandardTypedData(bytes: data ?? Data()),
                ])
            }
        }
    }
}
