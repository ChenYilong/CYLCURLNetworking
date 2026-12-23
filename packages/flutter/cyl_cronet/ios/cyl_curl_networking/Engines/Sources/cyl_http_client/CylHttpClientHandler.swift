// The `cyl_http_client` channel of CylHttpClient (lib/cyl_http_client.dart) on iOS. The work is in CylNativeClient.swift (ios/Sources/CYLBridgeClient of the library).
// Built only when the environment variable CYL_NETWORKING_ENGINES is `libcurl` or `cronet` (see Package.swift);
// CylCronetPlugin.register then calls `CylHttpClientHandler.register(with:)`.
// Run on an iOS simulator with both traits by scripts/verify-flutter/run.sh.
//
// iOS: the engine is the package trait (libcurl or Cronet), not a runtime choice: "okhttp" and the other engine fail
// with `unsupported`. Each client has its own settings (libcurl: its own URLSession; Cronet: the `resolve` header of each
// request), so any number of clients can exist, also after CylCronet.start and after a hot restart.
// Limits: Cronet needs CylCronet.start() first (`not_started`), always follows redirects (`unsupported` with
// followRedirects=false), has no connect timeout and reports no protocol (empty).
@_spi(CylBridge) import CYLBridgeClient
import Flutter
import Foundation

public final class CylHttpClientHandler: NSObject {
    private let lock = NSLock()
    private var clients: [Int: CylNativeClient] = [:]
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
            // Call IDs restart at 1 after a hot restart and are unique within one run: every client is asked.
            let id = args["callId"] as? Int ?? 0
            lock.lock(); let all = Array(clients.values); lock.unlock()
            all.forEach { $0.cancel(callId: id) }
            result(nil)
        case "closeClient":
            lock.lock(); let client = clients.removeValue(forKey: args["clientId"] as? Int ?? 0); lock.unlock()
            client?.close()
            result(nil)
        default: result(FlutterMethodNotImplemented)
        }
    }

    private func newClient(_ config: [String: Any], _ result: @escaping FlutterResult) {
        do {
            let client = try CylNativeClient(config: config)
            lock.lock(); defer { lock.unlock() }
            let id = nextClient; nextClient += 1
            clients[id] = client
            result(id)
        } catch let error as CylNativeError {
            result(FlutterError(code: error.code, message: error.message, details: nil))
        } catch {
            result(FlutterError(code: "unsupported", message: "\(error)", details: nil))
        }
    }

    private func execute(_ args: [String: Any], _ result: @escaping FlutterResult) {
        let clientId = args["clientId"] as? Int ?? 0
        lock.lock(); let client = clients[clientId]; lock.unlock()
        guard let client else {
            return result(FlutterError(code: "not_started", message: "unknown client \(clientId)", details: nil))
        }
        guard let url = args["url"] as? String else {
            return result(FlutterError(code: "invalid_argument", message: "bad url", details: nil))
        }
        client.execute(callId: args["callId"] as? Int ?? 0, url: url, method: args["method"] as? String ?? "GET",
                       headers: args["headers"] as? [[String]] ?? [],
                       body: (args["body"] as? FlutterStandardTypedData)?.data) { outcome in
            DispatchQueue.main.async {
                switch outcome {
                case let .success(response):
                    result([
                        "code": response.code, "message": response.message, "url": response.url,
                        "protocol": response.proto, "engine": response.engine, "headers": response.headers,
                        "body": FlutterStandardTypedData(bytes: response.body),
                    ])
                case let .failure(error):
                    result(FlutterError(code: error.code, message: error.message, details: nil))
                }
            }
        }
    }
}
