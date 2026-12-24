// NativeModules.CylHttpClient on iOS, the bridge of createClient() in src/client.ts. The work is in CylNativeClient.swift (ios/Sources/CYLBridgeClient of the library).
// Built only when the environment variable CYL_NETWORKING_ENGINES is `libcurl` or `cronet` (see Package.swift).
// Run on an iOS simulator with both traits by scripts/verify-react-native/run.sh.
//
// iOS: the engine is the package trait (libcurl or Cronet), not a runtime choice: "okhttp" and the other engine reject
// with `unsupported`. Each client has its own settings (libcurl: its own URLSession; Cronet: the `resolve` header of each
// request), so any number of clients can exist, also after CylCronet.start and after a reload.
// Limits: Cronet needs CylCronet.start() first (`not_started`), always follows redirects (`unsupported` with
// followRedirects=false), has no connect timeout and reports no protocol (empty).
@_spi(CylBridge) import CYLBridgeClient
import Foundation
import React

@objc(RNCylHttpClient)
public final class RNCylHttpClient: NSObject {
    @objc static func requiresMainQueueSetup() -> Bool { false }

    private let lock = NSLock()
    private var clients: [Int: CylNativeClient] = [:]
    private var nextClient = 1

    @objc(newClient:resolve:reject:)
    func newClient(_ config: [String: Any], resolve: @escaping RCTPromiseResolveBlock,
                   reject: @escaping RCTPromiseRejectBlock) {
        do {
            let client = try CylNativeClient(config: config)
            lock.lock(); defer { lock.unlock() }
            let id = nextClient; nextClient += 1
            clients[id] = client
            resolve(id)
        } catch let error as CylNativeError {
            reject(error.code, error.message, nil)
        } catch {
            reject("unsupported", "\(error)", error)
        }
    }

    // The eight parameters are the native method of NativeModules.CylHttpClient (six arguments of src/client.ts and the
    // promise's resolve and reject, the same on Android): changing them changes the JavaScript contract.
    @objc(execute:callId:url:method:headers:bodyBase64:resolve:reject:)
    func execute(_ clientId: Int, callId: Int, url: String, method: String, headers: [[String]], bodyBase64: String?,
                 resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        lock.lock(); let client = clients[clientId]; lock.unlock()
        guard let client else { return reject("not_started", "unknown client \(clientId)", nil) }
        client.execute(callId: callId, url: url, method: method, headers: headers,
                       body: bodyBase64.flatMap { Data(base64Encoded: $0) }) { result in
            switch result {
            case let .success(response):
                resolve([
                    "code": response.code, "message": response.message, "url": response.url,
                    "protocol": response.proto, "engine": response.engine, "headers": response.headers,
                    "bodyBase64": response.body.base64EncodedString(),
                ])
            case let .failure(error):
                reject(error.code, error.message, nil)
            }
        }
    }

    /// Call IDs are unique in the app, so every client is asked; only the one that runs the call acts.
    @objc(cancel:resolve:reject:)
    func cancel(_ callId: Int, resolve: @escaping RCTPromiseResolveBlock, reject _: @escaping RCTPromiseRejectBlock) {
        lock.lock(); let all = Array(clients.values); lock.unlock()
        all.forEach { $0.cancel(callId: callId) }
        resolve(nil)
    }

    @objc(closeClient:resolve:reject:)
    func closeClient(_ clientId: Int, resolve: @escaping RCTPromiseResolveBlock, reject _: @escaping RCTPromiseRejectBlock) {
        lock.lock(); let client = clients.removeValue(forKey: clientId); lock.unlock()
        client?.close()
        resolve(nil)
    }

    /// React Native calls this when the bridge goes away (a reload): stop what is running.
    @objc func invalidate() {
        lock.lock(); let all = Array(clients.values); clients = [:]; lock.unlock()
        all.forEach { $0.invalidate() }
    }
}
