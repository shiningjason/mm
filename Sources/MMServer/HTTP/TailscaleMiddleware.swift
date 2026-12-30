import HTTPTypes
import Hummingbird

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
