// [EN] One entry point over the two engines. The package trait picks which one is built in: `libcurl` (default) or `Cronet`.
// [CN] 两个网络引擎的统一入口。由 SwiftPM trait 决定编入哪一个：`libcurl`（默认）或 `Cronet`。
import Foundation
#if Cronet
import CYLCronet
#elseif libcurl
import CYLCurl
#endif

public enum CYLNetworkEngine {
#if Cronet
    public static let name = "Cronet"
#elseif libcurl
    public static let name = "libcurl"
#else
    public static let name = "URLSession"
#endif

#if !Cronet
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
#if libcurl
        CYLCurlProtocol.install(into: configuration, with: CYLCurlConfiguration.default())
#endif
        return URLSession(configuration: configuration)
    }()
#endif

    /// Sends one request. With Cronet, `CYLCronet.start(options:)` must have been called first.
    public static func data(for request: URLRequest,
                            completion: @escaping @Sendable (Data?, Int, Error?) -> Void) {
#if Cronet
        CYLCronet.request(url: request.url?.absoluteString ?? "", method: request.httpMethod ?? "GET",
                          headers: request.allHTTPHeaderFields, body: request.httpBody) { response, error in
            completion(response?.body, response?.status ?? 0, error)
        }
#else
        session.dataTask(with: request) { data, response, error in
            completion(data, (response as? HTTPURLResponse)?.statusCode ?? 0, error)
        }.resume()
#endif
    }
}
