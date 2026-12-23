import Foundation
import HTTPTypes
import Hummingbird
import MMCore
import MMGit

extension Response {
    static func json(_ value: some Encodable, status: HTTPResponse.Status = .ok) throws -> Response {
        let data = try API.makeEncoder().encode(value)
        return Response(
            status: status, headers: [.contentType: "application/json"],
            body: ResponseBody(byteBuffer: ByteBuffer(bytes: data)))
    }
}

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

/// Turns errors into JSON, marks the API version and keeps source code out of HTTP caches.
struct ResponseMiddleware<Context: RequestContext>: RouterMiddleware {
    func handle(
        _ request: Request, context: Context,
        next: (Request, Context) async throws -> Response
    ) async throws -> Response {
        var response: Response
        do {
            response = try await next(request, context)
        } catch {
            let mapped = APIError(mapping: error)
            response = try .json(ErrorResponse(code: mapped.code), status: mapped.status)
        }
        response.headers[.cacheControl] = "no-store"
        if let name = HTTPField.Name(API.versionHeader) {
            response.headers[name] = String(API.version)
        }
        return response
    }
}

/// Rejects requests without a Tailscale user, which is what public Funnel traffic looks like.
/// Local programs can forge this header, so it never replaces the device token.
struct TailscaleMiddleware<Context: RequestContext>: RouterMiddleware {
    func handle(
        _ request: Request, context: Context,
        next: (Request, Context) async throws -> Response
    ) async throws -> Response {
        guard let name = HTTPField.Name("Tailscale-User-Login"),
            let login = request.headers[name], !login.isEmpty
        else { throw APIError(.forbidden, .forbidden) }
        return try await next(request, context)
    }
}

struct DeviceMiddleware<Context: RequestContext>: RouterMiddleware {
    let devices: DeviceStore

    func handle(
        _ request: Request, context: Context,
        next: (Request, Context) async throws -> Response
    ) async throws -> Response {
        let prefix = "Bearer "
        guard let header = request.headers[.authorization], header.hasPrefix(prefix),
            await devices.isValid(token: String(header.dropFirst(prefix.count)))
        else { throw APIError(.unauthorized, .unauthorized) }
        return try await next(request, context)
    }
}
