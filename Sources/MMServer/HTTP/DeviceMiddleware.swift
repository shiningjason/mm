import Hummingbird

/// Lets only paired phones through.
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
