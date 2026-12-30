import Foundation
import Hummingbird
import Logging
import MMCore

/// The read-only API. Pairing is the only endpoint that changes anything on the Mac.
public struct APIServer: Sendable {
    private static let maxPairRequestSize = 4096

    private let identity: MacIdentity
    private let macName: String
    private let devices: DeviceStore
    private let library: WorktreeLibrary

    public init(
        identity: MacIdentity, macName: String, devices: DeviceStore, library: WorktreeLibrary
    ) {
        self.identity = identity
        self.macName = macName
        self.devices = devices
        self.library = library
    }

    /// Serves requests until the server fails or the task is cancelled. Leaves handling signals to the caller.
    public func run(port: Int) async throws {
        try await makeApplication(port: port).runService(gracefulShutdownSignals: [])
    }

    /// Listens only on loopback. Tailscale Serve provides HTTPS inside the tailnet.
    package func makeApplication(port: Int) -> some ApplicationProtocol {
        var logger = Logger(label: "mm.server")
        logger.logLevel = .error
        return Application(
            router: makeRouter(),
            configuration: ApplicationConfiguration(address: .hostname("127.0.0.1", port: port)),
            logger: logger)
    }

    private func makeRouter() -> Router<BasicRequestContext> {
        let router = Router()
        router.add(middleware: ResponseMiddleware())
        router.add(middleware: TailscaleMiddleware())
        router.post("v1/pair") { request, _ in try await pair(request) }

        let worktrees = router.group("v1/worktrees").add(middleware: DeviceMiddleware(devices: devices))
        worktrees.get { _, _ in
            try Response.json(WorktreesResponse(worktrees: await library.openWorktrees()))
        }
        worktrees.get(":id/changes") { _, context in
            let id = try context.parameters.require("id")
            return try await Response.json(library.changes(id: id))
        }
        worktrees.get(":id/diff") { request, context in
            let id = try context.parameters.require("id")
            return try await Response.json(library.diff(of: requiredPath(request), id: id))
        }
        worktrees.get(":id/tree") { request, context in
            let id = try context.parameters.require("id")
            let path = request.uri.queryParameters["path"].map(String.init) ?? ""
            return try await Response.json(library.entries(in: path, id: id))
        }
        worktrees.get(":id/file") { request, context in
            let id = try context.parameters.require("id")
            return try await Response.json(library.content(of: requiredPath(request), id: id))
        }
        return router
    }

    private func requiredPath(_ request: Request) throws -> String {
        guard let path = request.uri.queryParameters["path"] else {
            throw APIError(.badRequest, .badRequest)
        }
        return String(path)
    }

    private func pair(_ request: Request) async throws -> Response {
        let body = try await request.body.collect(upTo: Self.maxPairRequestSize)
        // The phone only needs to know that the request was wrong, not why.
        guard let pairing = try? API.makeDecoder().decode(PairRequest.self, from: Data(buffer: body))
        else { throw APIError(.badRequest, .badRequest) }
        let token = try await devices.pair(name: pairing.deviceName, code: pairing.code)
        return try .json(PairResponse(token: token, macID: identity.id, macName: macName))
    }
}
