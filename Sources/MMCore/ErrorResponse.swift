/// The body of every failed request.
public struct ErrorResponse: Codable, Sendable, Equatable {
    public enum Code: String, Codable, Sendable {
        case badRequest, unauthorized, invalidPairingCode, forbidden, notFound
        case gitFailed, timedOut, tooLarge, internalError
    }

    public var code: Code

    public init(code: Code) {
        self.code = code
    }
}
