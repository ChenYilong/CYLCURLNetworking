import CYLCronet
import Foundation
import React

/// Forwards NativeModules.CylCronet to CYLCronet (the CYLCURLNetworking Swift package).
/// RNCylCronet.m registers these methods with React Native.
@objc(RNCylCronet)
final class RNCylCronet: NSObject {
    @objc static func requiresMainQueueSetup() -> Bool { false }

    @objc(start:resolve:reject:)
    func start(_ options: [String: Any], resolve: @escaping RCTPromiseResolveBlock,
               reject _: @escaping RCTPromiseRejectBlock) {
        let parsed = CYLCronetOptions()
        parsed.enableQuic = options["enableQuic"] as? Bool ?? true
        parsed.enableHttp2 = options["enableHttp2"] as? Bool ?? true
        parsed.enableBrotli = options["enableBrotli"] as? Bool ?? true
        parsed.userAgent = options["userAgent"] as? String
        parsed.hostMappings = options["hostMappings"] as? [String: String] ?? [:]
        // Cronet must start on the main thread.
        DispatchQueue.main.async {
            CYLCronet.start(options: parsed)
            resolve(nil)
        }
    }

    @objc(setHostMappings:resolve:reject:)
    func setHostMappings(_ hostMappings: [String: String], resolve: @escaping RCTPromiseResolveBlock,
                         reject _: @escaping RCTPromiseRejectBlock) {
        CYLCronet.setHostMappings(hostMappings)
        resolve(nil)
    }

    @objc(request:method:headers:bodyBase64:resolve:reject:)
    func request(_ url: String, method: String, headers: [String: String], bodyBase64: String?,
                 resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        let body = bodyBase64.flatMap { Data(base64Encoded: $0) }
        CYLCronet.request(url: url, method: method, headers: headers, body: body) { response, error in
            guard let response = response else {
                let notStarted = (error as NSError?)?.domain == CYLCronet.errorDomain
                reject(notStarted ? "not_started" : "network", error?.localizedDescription ?? "request failed", error)
                return
            }
            resolve([
                "url": response.url,
                "status": response.status,
                "headers": response.headers,
                "bodyBase64": response.body.base64EncodedString(),
            ])
        }
    }
}
