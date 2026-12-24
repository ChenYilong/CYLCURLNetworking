import CYLCronet
import Flutter
import UIKit
#if canImport(cyl_http_client)
import cyl_http_client
#endif

/// Forwards the `cyl_cronet` channel to `CYLCronet` (the CYLCURLNetworking Swift package).
public class CylCronetPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "cyl_cronet", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(CylCronetPlugin(), channel: channel)
    #if canImport(cyl_http_client)
    CylHttpClientHandler.register(with: registrar) // only when CYL_NETWORKING_ENGINES is set (Package.swift)
    #endif
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "start":
      let options = CYLCronetOptions()
      options.enableQuic = args["enableQuic"] as? Bool ?? true
      options.enableHttp2 = args["enableHttp2"] as? Bool ?? true
      options.enableBrotli = args["enableBrotli"] as? Bool ?? true
      options.userAgent = args["userAgent"] as? String
      options.hostMappings = args["hostMappings"] as? [String: String] ?? [:]
      CYLCronet.start(options: options)
      result(nil)
    case "setHostMappings":
      CYLCronet.setHostMappings(args["hostMappings"] as? [String: String] ?? [:])
      result(nil)
    case "request":
      guard let url = args["url"] as? String else {
        result(FlutterError(code: "invalid_argument", message: "url is required", details: nil))
        return
      }
      let body = (args["body"] as? FlutterStandardTypedData)?.data
      CYLCronet.request(
        url: url,
        method: args["method"] as? String ?? "GET",
        headers: args["headers"] as? [String: String],
        body: body
      ) { response, error in
        DispatchQueue.main.async {
          if let response = response {
            result([
              "url": response.url,
              "status": response.status,
              "headers": response.headers,
              "body": FlutterStandardTypedData(bytes: response.body),
            ])
          } else {
            let notStarted = (error as NSError?)?.domain == CYLCronet.errorDomain
            result(FlutterError(
              code: notStarted ? "not_started" : "network",
              message: error?.localizedDescription ?? "request failed", details: nil))
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
