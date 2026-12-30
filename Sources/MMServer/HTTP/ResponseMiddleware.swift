import HTTPTypes
import Hummingbird
import MMCore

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
