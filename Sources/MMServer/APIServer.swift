import Foundation
import Hummingbird
import Logging
import MMCore
import MMGit

/// The read-only API. Pairing is the only endpoint that changes anything on the Mac.
public struct APIServer: Sendable {
    private static let maxPairRequestSize = 4096

    private let identity: MacIdentity
    private let macName: String
    private let devices: DeviceStore
    private let codes: PairingCodes
    private let library: WorktreeLibrary

    public init(
        identity: MacIdentity, macName: String, devices: DeviceStore, codes: PairingCodes,
        library: WorktreeLibrary
    ) {
        self.identity = identity
        self.macName = macName
        self.devices = devices
        self.codes = codes
        self.library = library
    }

    /// Listens only on loopback. Tailscale Serve provides HTTPS inside the tailnet.
    public func makeApplication(port: Int) -> some ApplicationProtocol {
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
            let snapshot = try await library.snapshot(id: id, allowsCached: false)
            return try Response.json(
                ChangesResponse(
                    baseName: snapshot.base.name, lastChanged: snapshot.lastChanged,
                    files: snapshot.files.map(\.change)))
        }
        worktrees.get(":id/diff") { request, context in
            let id = try context.parameters.require("id")
            let path = try requiredPath(request)
            let snapshot = try await library.snapshot(id: id, allowsCached: true)
            guard let file = snapshot.files.first(where: { $0.change.path == path }) else {
                throw FileAccessError.notFound
            }
            return try Response.json(file)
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
        guard let pairing = try? API.makeDecoder().decode(PairRequest.self, from: Data(buffer: body))
        else { throw APIError(.badRequest, .badRequest) }
        let name = String(
            pairing.deviceName.filter { !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
                .prefix(64))
        guard !name.isEmpty else { throw APIError(.badRequest, .badRequest) }
        guard await codes.redeem(pairing.code) else {
            throw APIError(.forbidden, .invalidPairingCode)
        }
        let token = try await devices.add(name: name)
        return try .json(PairResponse(token: token, macID: identity.id, macName: macName))
    }
}
