import HTTPTypes
import Hummingbird
import MMCore
import MMGit

/// A failed request, as the phone sees it.
struct APIError: Error {
    let status: HTTPResponse.Status
    let code: ErrorResponse.Code

    init(_ status: HTTPResponse.Status, _ code: ErrorResponse.Code) {
        self.status = status
        self.code = code
    }

    /// Maps any error to a code without exposing paths or git messages.
    init(mapping error: any Error) {
        switch error {
        case let error as APIError: self = error
        case PairingError.invalidName: self.init(.badRequest, .badRequest)
        case PairingError.invalidCode: self.init(.forbidden, .invalidPairingCode)
        case is FileAccessError: self.init(.notFound, .notFound)
        case CommandError.timedOut: self.init(.gatewayTimeout, .timedOut)
        case CommandError.outputTooLarge: self.init(.contentTooLarge, .tooLarge)
        case is CommandError: self.init(.badGateway, .gitFailed)
        case let error as any HTTPResponseError where error.status == .notFound:
            self.init(.notFound, .notFound)
        case let error as any HTTPResponseError where error.status.kind == .clientError:
            self.init(error.status, .badRequest)
        default: self.init(.internalServerError, .internalError)
        }
    }
}
