import Cronet
import Foundation

/// A request that is running. `cancel()` ends it with `NSURLErrorCancelled`.
@objc(CYLCronetTask)
public final class CYLCronetTask: NSObject {
    private let stop: () -> Void

    init(_ stop: @escaping () -> Void) {
        self.stop = stop
    }

    @objc public func cancel() {
        stop()
    }
}

/// What one request reports, all on `CYLEngine.queue`.
@_spi(CYLCURLNetworking) public struct CYLExchangeEvents {
    /// A redirect to another URL. Returning false ends the request here, without any further event.
    public var redirect: (CYLHead, String) -> Bool
    public var response: (CYLHead) -> Void
    public var data: (Data) -> Void
    /// Bytes of the body handed to Cronet so far, and the body's size.
    public var sent: (Int64, Int64) -> Void
    /// The end of the request; the error is nil after a complete response.
    public var finish: (Error?) -> Void

    public init(redirect: @escaping (CYLHead, String) -> Bool, response: @escaping (CYLHead) -> Void,
                data: @escaping (Data) -> Void, sent: @escaping (Int64, Int64) -> Void = { _, _ in
                    // Only a caller that shows upload progress needs this.
                },
                finish: @escaping (Error?) -> Void) {
        self.redirect = redirect
        self.response = response
        self.data = data
        self.sent = sent
        self.finish = finish
    }
}

/// Status and headers of a response. `headers` joins the values of a repeated header with ", ".
@_spi(CYLCURLNetworking) public struct CYLHead {
    public let url: String
    public let status: Int
    public let headers: [String: String]

    public init(url: String, status: Int, headers: [String: String]) {
        self.url = url
        self.status = status
        self.headers = headers
    }
}

/// One request and its response. Everything here runs on `CYLEngine.queue`.
/// The C objects hold the instance: once for the callbacks, and once for the upload until Cronet closes it.
final class CYLExchange {
    private let engine: CYLEngine
    private let url: String
    /// Without any progress for this long, the request ends with `NSURLErrorTimedOut`.
    private let idleTimeout: TimeInterval
    private let events: CYLExchangeEvents
    private var silenced = false
    private var request: Cronet_UrlRequestPtr?
    private var callback: Cronet_UrlRequestCallbackPtr?
    private var provider: Cronet_UploadDataProviderPtr?
    private var upload = Data()
    private var uploaded = 0
    private var timer: DispatchWorkItem?
    private var stopCode: Int?

    init(engine: CYLEngine, url: String, idleTimeout: TimeInterval, events: CYLExchangeEvents) {
        self.engine = engine
        self.url = url
        self.idleTimeout = idleTimeout > 0 ? idleTimeout : 60
        self.events = events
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
                if stopCode != nil { Cronet_UrlRequest_Cancel(request) }
            } else {
                finish(error(NSURLErrorDomain, NSURLErrorBadURL, "invalid request (\(result.rawValue))"))
            }
        }
    }

    func stop(_ code: Int) {
        // Also kept when the request is not created yet: `start` then cancels it.
        stopCode = code
        guard let request = request else { return }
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
                CYLExchange.uploader(provider).restartTimer()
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
        if count > 0 { restartTimer() }  // bytes are flowing: that is progress, as the idle time is meant
        events.sent(Int64(uploaded), Int64(upload.count))
        Cronet_UploadDataSink_OnReadSucceeded(sink, UInt64(count), false)
    }

    private func makeCallback() -> Cronet_UrlRequestCallbackPtr {
        let callback: Cronet_UrlRequestCallbackPtr = Cronet_UrlRequestCallback_CreateWith(
            { callback, request, info, location in
                let exchange = CYLExchange.listener(callback)
                exchange.restartTimer()
                if exchange.events.redirect(exchange.head(info), String(cString: location!)) {
                    Cronet_UrlRequest_FollowRedirect(request)
                } else {
                    exchange.silenced = true
                    Cronet_UrlRequest_Cancel(request)
                }
            },
            { callback, request, info in
                let exchange = CYLExchange.listener(callback)
                exchange.restartTimer()
                exchange.events.response(exchange.head(info))
                let buffer = Cronet_Buffer_Create()
                Cronet_Buffer_InitWithAlloc(buffer, 32 * 1024)
                // The request owns the buffer until it hands it back in the next callback.
                Cronet_UrlRequest_Read(request, buffer)
            },
            { callback, request, _, buffer, count in
                let exchange = CYLExchange.listener(callback)
                exchange.restartTimer()
                if let bytes = Cronet_Buffer_GetData(buffer) {
                    exchange.events.data(Data(bytes: bytes, count: Int(count)))
                }
                Cronet_UrlRequest_Read(request, buffer)
            },
            { callback, _, _ in CYLExchange.listener(callback).finish(nil) },
            { callback, _, _, failure in
                let exchange = CYLExchange.listener(callback)
                let code = Int(Cronet_Error_internal_error_code_get(failure))
                let message = String(cString: Cronet_Error_message_get(failure))
                exchange.finish(exchange.error(CYLCronet.networkErrorDomain, code, message))
            },
            { callback, _, _ in
                let exchange = CYLExchange.listener(callback)
                let code = exchange.stopCode ?? NSURLErrorCancelled
                exchange.finish(exchange.error(NSURLErrorDomain, code, "request ended before a response"))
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

    private func head(_ info: Cronet_UrlResponseInfoPtr?) -> CYLHead {
        var headers: [String: String] = [:]
        for index in 0..<Cronet_UrlResponseInfo_all_headers_list_size(info) {
            let header = Cronet_UrlResponseInfo_all_headers_list_at(info, index)
            let name = String(cString: Cronet_HttpHeader_name_get(header))
            let value = String(cString: Cronet_HttpHeader_value_get(header))
            headers[name] = headers[name].map { "\($0), \(value)" } ?? value
        }
        return CYLHead(url: String(cString: Cronet_UrlResponseInfo_url_get(info)),
                       status: Int(Cronet_UrlResponseInfo_http_status_code_get(info)), headers: headers)
    }

    private func error(_ domain: String, _ code: Int, _ message: String) -> NSError {
        NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    private func restartTimer() {
        timer?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.stop(NSURLErrorTimedOut) }
        timer = item
        CYLEngine.queue.asyncAfter(deadline: .now() + idleTimeout, execute: item)
    }

    private func finish(_ error: Error?) {
        timer?.cancel()
        if let request = request {
            Cronet_UrlRequest_Destroy(request)
            self.request = nil
        }
        engine.release()
        if !silenced { events.finish(error) }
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
