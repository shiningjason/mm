import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import MMCore
import MMServer
import MMTestSupport

/// A Mac that opens the `work` directory, which contains one repo.
struct Harness {
    let repo: TestRepo
    let clock = TestClock()
    let codes: PairingCodes
    let devices: DeviceStore
    let library: WorktreeLibrary
    let server: APIServer

    var state: URL { repo.sandbox.appending(path: "state") }
    var work: URL { repo.sandbox.appending(path: "work") }

    init() throws {
        let repo = try TestRepo("work/repo")
        try repo.write("a.txt", "old\n")
        try repo.commit()
        try self.init(repo: repo)
    }

    /// Starts with whatever state is already on disk, like a restart.
    init(repo: TestRepo) throws {
        self.repo = repo
        let state = repo.sandbox.appending(path: "state")
        let identity = try MacIdentity.load(from: state)
        codes = PairingCodes(now: { [clock] in clock.now })
        devices = try DeviceStore(directory: state, codes: codes, now: { [clock] in clock.now })
        library = WorktreeLibrary(
            fingerprintKey: identity.fingerprintKey,
            configuration: LibraryConfiguration(roots: [repo.sandbox.appending(path: "work")]),
            now: { [clock] in clock.now })
        server = APIServer(
            identity: identity, macName: "Test Mac", devices: devices, library: library)
    }

    func run<Value: Sendable>(
        _ body: @Sendable (any TestClientProtocol) async throws -> Value
    ) async throws -> Value {
        try await server.makeApplication(port: 0).test(.router) { try await body($0) }
    }
}

/// Requests as they arrive from Tailscale Serve.
extension TestClientProtocol {
    func send(
        _ uri: String, method: HTTPRequest.Method = .get, token: String? = nil,
        login: String? = "me@example.com", body: Data? = nil
    ) async throws -> TestResponse {
        var headers = HTTPFields()
        if let token { headers[.authorization] = "Bearer \(token)" }
        if let login, let name = HTTPField.Name("Tailscale-User-Login") { headers[name] = login }
        return try await execute(
            uri: uri, method: method, headers: headers, body: body.map { ByteBuffer(bytes: $0) })
    }

    func get<Value: Decodable>(_ uri: String, token: String, as type: Value.Type = Value.self) async throws -> Value {
        try await API.makeDecoder().decode(type, from: Data(buffer: send(uri, token: token).body))
    }

    func requestPairing(_ code: String) async throws -> TestResponse {
        let body = try API.makeEncoder().encode(PairRequest(code: code, deviceName: "iPhone"))
        return try await send("/v1/pair", method: .post, body: body)
    }

    func pair(with codes: PairingCodes) async throws -> String {
        let response = try await requestPairing(codes.issue())
        return try API.makeDecoder().decode(PairResponse.self, from: Data(buffer: response.body)).token
    }

    /// The base address of the first open worktree.
    func firstWorktree(token: String) async throws -> String? {
        let list: WorktreesResponse = try await get("/v1/worktrees", token: token)
        return list.worktrees.first.map { "/v1/worktrees/\($0.id)" }
    }
}
