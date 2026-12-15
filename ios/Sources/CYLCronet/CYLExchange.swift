import Cronet
import Foundation

/// A request that is running. `cancel()` ends it with `NSURLErrorCancelled`.
@objc(CYLCronetTask)
public final class CYLCronetTask: NSObject {
    private weak var exchange: CYLExchange?

    init(_ exchange: CYLExchange) {
        self.exchange = exchange
    }

    @objc public func cancel() {
        let exchange = self.exchange
        CYLEngine.queue.async { exchange?.stop(NSURLErrorCancelled) }
    }
}

/// One request and its response. Everything here runs on `CYLEngine.queue`.
/// The C objects hold the instance: once for the callbacks, and once for the upload until Cronet closes it.
final class CYLExchange {
    /// Without any progress for this long, the request ends with `NSURLErrorTimedOut`.
    private static let idleTimeout = DispatchTimeInterval.seconds(60)

    private let engine: CYLEngine
    private let url: String
    private let completion: (CYLCronetResponse?, Error?) -> Void
    private var request: Cronet_UrlRequestPtr?
    private var callback: Cronet_UrlRequestCallbackPtr?
    private var provider: Cronet_UploadDataProviderPtr?
    private var upload = Data()
    private var uploaded = 0
    private var received = Data()
    private var timer: DispatchWorkItem?
    private var stopCode: Int?

    init(engine: CYLEngine, url: String, completion: @escaping (CYLCronetResponse?, Error?) -> Void) {
        self.engine = engine
        self.url = url
        self.completion = completion
    }

    func start(method: String, headers: [String: String], body: Data?) {
        CYLEngine.queue.async { [self] in
            let params = Cronet_UrlRequestParams_Create()
            defer { Cronet_UrlRequestParams_Destroy(params) }
            Cronet_UrlRequestParams_http_method_set(params, method)
            var fields = headers
            if let body = body {
                if !fields.keys.contains(where: { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
                    fields["Content-Type"] = "application/octet-stream"
                }
                attach(body, to: params)
            }
            add(fields, to: params)
            callback = makeCallback()
            request = Cronet_UrlRequest_Create()
            var result = Cronet_UrlRequest_InitWithParams(request, engine.handle, url, params, callback,
                                                          CYLEngine.executor)
            if result == Cronet_RESULT_SUCCESS {
                result = Cronet_UrlRequest_Start(request)
            }
            if result == Cronet_RESULT_SUCCESS {
                restartTimer()
            } else {
                finish(nil, error(NSURLErrorDomain, NSURLErrorBadURL, "invalid request (\(result.rawValue))"))
            }
        }
    }

    func stop(_ code: Int) {
        guard let request = request else { return }
        stopCode = code
        Cronet_UrlRequest_Cancel(request)
    }

    private func add(_ headers: [String: String], to params: Cronet_UrlRequestParamsPtr?) {
        for (name, value) in headers {
            let header = Cronet_HttpHeader_Create()
            Cronet_HttpHeader_name_set(header, name)
            Cronet_HttpHeader_value_set(header, value)
            Cronet_UrlRequestParams_request_headers_add(params, header)
            Cronet_HttpHeader_Destroy(header)
        }
    }

    private func attach(_ body: Data, to params: Cronet_UrlRequestParamsPtr?) {
        upload = body
        provider = Cronet_UploadDataProvider_CreateWith(
            { provider in Int64(CYLExchange.uploader(provider).upload.count) },
            { provider, sink, buffer in CYLExchange.uploader(provider).send(to: sink, buffer) },
            { provider, sink in
                CYLExchange.uploader(provider).uploaded = 0
                Cronet_UploadDataSink_OnRewindSucceeded(sink)
            },
            { provider in
                let context = Cronet_UploadDataProvider_GetClientContext(provider)
                Cronet_UploadDataProvider_Destroy(provider)
                Unmanaged<CYLExchange>.fromOpaque(context!).release()
            })
        Cronet_UploadDataProvider_SetClientContext(provider, Unmanaged.passRetained(self).toOpaque())
        Cronet_UrlRequestParams_upload_data_provider_set(params, provider)
        Cronet_UrlRequestParams_upload_data_provider_executor_set(params, CYLEngine.executor)
    }

    private func send(to sink: Cronet_UploadDataSinkPtr?, _ buffer: Cronet_BufferPtr?) {
        let count = min(upload.count - uploaded, Int(Cronet_Buffer_GetSize(buffer)))
        if count > 0, let target = Cronet_Buffer_GetData(buffer) {
            upload.copyBytes(to: target.assumingMemoryBound(to: UInt8.self), from: uploaded..<(uploaded + count))
        }
        uploaded += count
        Cronet_UploadDataSink_OnReadSucceeded(sink, UInt64(count), false)
    }

    private func makeCallback() -> Cronet_UrlRequestCallbackPtr {
        let callback: Cronet_UrlRequestCallbackPtr = Cronet_UrlRequestCallback_CreateWith(
            { callback, request, _, _ in
                CYLExchange.listener(callback).restartTimer()
                Cronet_UrlRequest_FollowRedirect(request)
            },
            { callback, request, _ in
                CYLExchange.listener(callback).restartTimer()
                let buffer = Cronet_Buffer_Create()
                Cronet_Buffer_InitWithAlloc(buffer, 32 * 1024)
                // The request owns the buffer until it hands it back in the next callback.
                Cronet_UrlRequest_Read(request, buffer)
            },
            { callback, request, _, buffer, count in
                let exchange = CYLExchange.listener(callback)
                exchange.restartTimer()
                if let bytes = Cronet_Buffer_GetData(buffer) {
                    exchange.received.append(bytes.assumingMemoryBound(to: UInt8.self), count: Int(count))
                }
                Cronet_UrlRequest_Read(request, buffer)
            },
            { callback, _, info in
                let exchange = CYLExchange.listener(callback)
                exchange.finish(exchange.response(info), nil)
            },
            { callback, _, _, failure in
                let exchange = CYLExchange.listener(callback)
                let code = Int(Cronet_Error_internal_error_code_get(failure))
                let message = String(cString: Cronet_Error_message_get(failure))
                exchange.finish(nil, exchange.error(CYLCronet.networkErrorDomain, code, message))
            },
            { callback, _, _ in
                let exchange = CYLExchange.listener(callback)
                let code = exchange.stopCode ?? NSURLErrorCancelled
                exchange.finish(nil, exchange.error(NSURLErrorDomain, code, "request ended before a response"))
            })
        Cronet_UrlRequestCallback_SetClientContext(callback, Unmanaged.passRetained(self).toOpaque())
        return callback
    }

    private static func listener(_ callback: Cronet_UrlRequestCallbackPtr?) -> CYLExchange {
        Unmanaged<CYLExchange>.fromOpaque(Cronet_UrlRequestCallback_GetClientContext(callback)!)
            .takeUnretainedValue()
    }

    private static func uploader(_ provider: Cronet_UploadDataProviderPtr?) -> CYLExchange {
        Unmanaged<CYLExchange>.fromOpaque(Cronet_UploadDataProvider_GetClientContext(provider)!)
            .takeUnretainedValue()
    }

    private func response(_ info: Cronet_UrlResponseInfoPtr?) -> CYLCronetResponse {
        var headers: [String: String] = [:]
        for index in 0..<Cronet_UrlResponseInfo_all_headers_list_size(info) {
            let header = Cronet_UrlResponseInfo_all_headers_list_at(info, index)
            let name = String(cString: Cronet_HttpHeader_name_get(header))
            let value = String(cString: Cronet_HttpHeader_value_get(header))
            headers[name] = headers[name].map { "\($0), \(value)" } ?? value
        }
        return CYLCronetResponse(url: String(cString: Cronet_UrlResponseInfo_url_get(info)),
                                 status: Int(Cronet_UrlResponseInfo_http_status_code_get(info)),
                                 headers: headers, body: received)
    }

    private func error(_ domain: String, _ code: Int, _ message: String) -> NSError {
        NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func restartTimer() {
        timer?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.stop(NSURLErrorTimedOut) }
        timer = item
        CYLEngine.queue.asyncAfter(deadline: .now() + CYLExchange.idleTimeout, execute: item)
    }

    private func finish(_ response: CYLCronetResponse?, _ error: Error?) {
        timer?.cancel()
        if let request = request {
            Cronet_UrlRequest_Destroy(request)
            self.request = nil
        }
        engine.release()
        let completion = self.completion
        DispatchQueue.global().async { completion(response, error) }
        // After this callback returns, its object and this instance can go.
        if let callback = callback {
            self.callback = nil
            CYLEngine.queue.async {
                let context = Cronet_UrlRequestCallback_GetClientContext(callback)
                Cronet_UrlRequestCallback_Destroy(callback)
                Unmanaged<CYLExchange>.fromOpaque(context!).release()
            }
        }
    }
}
