import Foundation

public extension Request {
    /// Fails the response when the status code is not in `acceptableStatusCodes`.
    @discardableResult
    func validate<S: Sequence>(statusCode acceptableStatusCodes: S) -> Self where S.Element == Int {
        addValidator { [unowned self] in
            guard let status = response?.statusCode, !acceptableStatusCodes.contains(status) else { return nil }
            return .responseValidationFailed(reason: .unacceptableStatusCode(code: status))
        }
        return self
    }

    /// Fails the response when its `Content-Type` matches none of the types; `*` matches any part.
    @discardableResult
    func validate<S: Sequence>(contentType acceptableContentTypes: S) -> Self where S.Element == String {
        let accepted = Array(acceptableContentTypes)
        addValidator { [unowned self] in Request.check(response, against: accepted) }
        return self
    }

    /// Status 200 to 299, and a `Content-Type` that the request's `Accept` header allows.
    @discardableResult
    func validate() -> Self {
        validate(statusCode: 200..<300)
        addValidator { [unowned self] in
            guard let accept = request?.value(forHTTPHeaderField: "Accept") else { return nil }
            return Request.check(response, against: accept.components(separatedBy: ","))
        }
        return self
    }

    private static func check(_ response: HTTPURLResponse?, against accepted: [String]) -> AFError? {
        guard let received = response?.mimeType?.lowercased() else { return nil }
        let have = received.split(separator: "/")
        let matches = accepted.contains { type in
            let want = type.split(separator: ";")[0].trimmingCharacters(in: .whitespaces).lowercased().split(separator: "/")
            return want.count == 2 && have.count == 2 && zip(want, have).allSatisfy { $0 == "*" || $0 == $1 }
        }
        if matches { return nil }
        return .responseValidationFailed(reason: .unacceptableContentType(acceptableContentTypes: accepted,
                                                                          responseContentType: received))
    }
}

public extension DataRequest {
    typealias Validation = (URLRequest?, HTTPURLResponse, Data?) -> Result<Void, Error>

    @discardableResult
    func validate(_ validation: @escaping Validation) -> Self {
        addValidator { [unowned self] in
            guard let response = response, case let .failure(error) = validation(request, response, data) else {
                return nil
            }
            return .responseValidationFailed(reason: .customValidationFailed(error: error))
        }
        return self
    }
}
