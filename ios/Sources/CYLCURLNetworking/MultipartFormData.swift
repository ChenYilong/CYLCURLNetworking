import Foundation
import UniformTypeIdentifiers

/// A `multipart/form-data` body. It is built in memory.
public final class MultipartFormData {
    public let boundary = "cyl.boundary.\(UUID().uuidString)"
    private var parts = Data()
    private var failure: AFError?

    public init() {}

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }
    public var contentLength: UInt64 { UInt64(parts.count) }

    public func append(_ data: Data, withName name: String, fileName: String? = nil, mimeType: String? = nil) {
        var head = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(quoted(name))\""
        if let fileName = fileName { head += "; filename=\"\(quoted(fileName))\"" }
        if let mimeType = mimeType { head += "\r\nContent-Type: \(mimeType)" }
        parts.append(Data((head + "\r\n\r\n").utf8))
        parts.append(data)
        parts.append(Data("\r\n".utf8))
    }

    public func append(_ fileURL: URL, withName name: String) {
        let type = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        append(fileURL, withName: name, fileName: fileURL.lastPathComponent, mimeType: type)
    }

    public func append(_ fileURL: URL, withName name: String, fileName: String, mimeType: String) {
        do {
            append(try Data(contentsOf: fileURL, options: .mappedIfSafe), withName: name, fileName: fileName,
                   mimeType: mimeType)
        } catch {
            failure = .multipartEncodingFailed(reason: .bodyPartFileNotReadable(at: fileURL))
        }
    }

    public func encode() throws -> Data {
        if let failure = failure { throw failure }
        return parts + Data("--\(boundary)--\r\n".utf8)
    }

    /// A quote or a line break in a name would end the header early.
    private func quoted(_ text: String) -> String {
        text.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "%0D")
            .replacingOccurrences(of: "\n", with: "%0A")
    }
}
