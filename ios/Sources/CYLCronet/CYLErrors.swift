import Foundation

/// Cronet's errors in `NSURLErrorDomain`, which callers and retry policies understand.
/// Chromium's own error stays in `userInfo`.
@_spi(CYLCURLNetworking) public enum CYLErrors {
    private static let codes: [Int: Int] = [
        -7: NSURLErrorTimedOut, -21: NSURLErrorNetworkConnectionLost, -100: NSURLErrorNetworkConnectionLost,
        -101: NSURLErrorNetworkConnectionLost, -102: NSURLErrorCannotConnectToHost, -105: NSURLErrorCannotFindHost,
        -106: NSURLErrorNotConnectedToInternet, -107: NSURLErrorSecureConnectionFailed, -118: NSURLErrorTimedOut,
        -200: NSURLErrorServerCertificateUntrusted, -201: NSURLErrorServerCertificateHasBadDate,
        -202: NSURLErrorServerCertificateHasUnknownRoot, -310: NSURLErrorHTTPTooManyRedirects,
        -324: NSURLErrorBadServerResponse
    ]

    public static func urlError(_ error: Error, url: URL?) -> Error {
        let error = error as NSError
        guard error.domain == CYLCronet.networkErrorDomain else { return error }
        // Every other -2xx is about the certificate.
        let fallback = (-299 ... -200).contains(error.code) ? NSURLErrorServerCertificateUntrusted : NSURLErrorUnknown
        var info: [String: Any] = [
            NSLocalizedDescriptionKey: error.localizedDescription,
            NSUnderlyingErrorKey: error,
            CYLCronet.netErrorKey: error.code
        ]
        info[NSURLErrorFailingURLErrorKey] = url
        info[NSURLErrorFailingURLStringErrorKey] = url?.absoluteString
        return NSError(domain: NSURLErrorDomain, code: codes[error.code] ?? fallback, userInfo: info)
    }
}
