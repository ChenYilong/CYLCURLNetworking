// UNVERIFIED (not compiled): NativeModules.CylHttpClient on iOS, the bridge of createClient() in src/client.ts.
// Not part of Package.swift; see Package.engines.swift and docs/Usage-ReactNative.md to enable it.
//
// iOS limits (CYLNetworkEngine.data(for:) returns only the body and the status code):
//  - the engine is the package trait (libcurl or Cronet), not a runtime choice: "okhttp" and the other engine reject with `unsupported`;
//  - the response has no headers, no final URL and no protocol; `headers` is empty and `url` is the request URL;
//  - cancel() takes effect when the engine returns (the engine API has no abort); the call then rejects with `canceled`;
//  - HTTPDNS: libcurl takes a `CYLNetworkDNSResolving`, Cronet takes the `resolve` header per request (CYLSNI).
import CYLNetworkEngine
import Foundation
import React

@objc(RNCylHttpClient)
public final class RNCylHttpClient: NSObject {
    @objc static func requiresMainQueueSetup() -> Bool { false }

    private final class Resolver: CYLNetworkDNSResolving {
        let mappings: [String: String]
        init(_ mappings: [String: String]) { self.mappings = mappings }
        func resolve(domain: String) -> [String]? { mappings[domain.lowercased()].map { [$0] } }
    }

    private struct Client {
        let config: [String: Any]
        let resolver: Resolver
    }

    private let lock = NSLock()
    private var clients: [Int: Client] = [:]
    private var running: Set<Int> = []
    private var canceled: Set<Int> = []   // the engine API cannot abort a request: a cancelled call settles as soon as it returns
    private var nextClient = 1

    @objc(newClient:resolve:reject:)
    func newClient(_ config: [String: Any], resolve: @escaping RCTPromiseResolveBlock,
                   reject: @escaping RCTPromiseRejectBlock) {
        let engine = config["engine"] as? String ?? "default"
        let current = CYLNetworkEngine.name.lowercased()   // "libcurl" or "cronet"
        guard engine == "default" || engine == current else {
            reject("unsupported", "this build has the \(current) engine only; the engine is chosen by the Swift package trait", nil)
            return
        }
        let mappings = (config["hostMappings"] as? [String: String] ?? [:]).reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }
        let configuration = CYLNetworkEngine.current.makeConfiguration()
        let resolver = Resolver(mappings)
        configuration.dnsResolver = resolver
        configuration.isBuiltInRedirectionEnabled = config["followRedirects"] as? Bool ?? true
        if let ms = config["connectTimeoutMs"] as? Double, ms > 0, current == "libcurl" { configuration.connectTimeoutInterval = ms / 1000 }
        do {
            try CYLNetworkEngine.current.configure(configuration)   // Cronet: throws alreadyStarted after the first start
        } catch {
            reject("unsupported", "\(error)", error)
            return
        }
        lock.lock(); defer { lock.unlock() }
        let id = nextClient; nextClient += 1
        clients[id] = Client(config: config, resolver: resolver)
        resolve(id)
    }

    @objc(execute:callId:url:method:headers:bodyBase64:resolve:reject:)
    func execute(_ clientId: Int, callId: Int, url: String, method: String, headers: [[String]], bodyBase64: String?,
                 resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        lock.lock(); let client = clients[clientId]; lock.unlock()
        guard client != nil else { reject("not_started", "unknown client \(clientId)", nil); return }
        guard let target = URL(string: url) else { reject("invalid_argument", "bad url", nil); return }
        var request = URLRequest(url: target)
        request.httpMethod = method
        for pair in headers where pair.count == 2 { request.addValue(pair[1], forHTTPHeaderField: pair[0]) }
        request.httpBody = bodyBase64.flatMap { Data(base64Encoded: $0) }
        lock.lock(); running.insert(callId); lock.unlock()
        CYLNetworkEngine.data(for: request) { [weak self] data, status, error in
            guard let self else { return }
            self.lock.lock()
            self.running.remove(callId)
            let wasCanceled = self.canceled.remove(callId) != nil
            self.lock.unlock()
            if wasCanceled { reject("canceled", "canceled", nil); return }
            if let error {
                reject("network", error.localizedDescription, error)
                return
            }
            resolve([
                "code": status, "message": HTTPURLResponse.localizedString(forStatusCode: status),
                "url": url, "protocol": "", "engine": CYLNetworkEngine.name,
                "headers": [[String]](), "bodyBase64": (data ?? Data()).base64EncodedString(),
            ])
        }
    }

    @objc(cancel:resolve:reject:)
    func cancel(_ callId: Int, resolve: @escaping RCTPromiseResolveBlock, reject _: @escaping RCTPromiseRejectBlock) {
        lock.lock(); if running.contains(callId) { canceled.insert(callId) }; lock.unlock()
        resolve(nil)
    }

    @objc(closeClient:resolve:reject:)
    func closeClient(_ clientId: Int, resolve: @escaping RCTPromiseResolveBlock, reject _: @escaping RCTPromiseRejectBlock) {
        lock.lock(); clients[clientId] = nil; lock.unlock()
        resolve(nil)
    }
}
