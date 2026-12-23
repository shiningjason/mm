import Foundation
import MMCore

public enum ClientError: Error, Equatable {
    /// The Mac is asleep, offline or not on the tailnet.
    case offline
    /// The Mac no longer accepts this phone.
    case unpaired
    /// The Mac app is too old for this phone.
    case macOutdated
    /// This app is too old for the Mac.
    case phoneOutdated
    case server(ErrorResponse.Code)
    case invalidResponse
}

/// Sends requests to one Mac.
public struct APIClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private static let reachTimeout: TimeInterval = 25
    /// One answer can take several git commands, and the Mac allows 20 seconds for each.
    private static let gitTimeout: TimeInterval = 90

    private let server: URL
    private let token: String?
    private let transport: Transport

    init(server: URL, token: String?, transport: @escaping Transport) {
        self.server = server
        self.token = token
        self.transport = transport
    }

    /// Keeps source code out of disk caches and never forwards the token to another address.
    public static let network: Transport = { request in
        try await session.data(for: request, delegate: RedirectBlocker())
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    func pair(code: String, deviceName: String) async throws -> PairResponse {
        var request = URLRequest(url: server.appending(path: "v1/pair"), timeoutInterval: Self.reachTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try API.makeEncoder().encode(PairRequest(code: code, deviceName: deviceName))
        return try await send(request)
    }

    func worktrees() async throws -> WorktreesResponse {
        try await get("v1/worktrees", timeout: Self.reachTimeout)
    }

    func changes(worktreeID: String) async throws -> ChangesResponse {
        try await get("v1/worktrees/\(worktreeID)/changes")
    }

    func diff(worktreeID: String, path: String) async throws -> FileDiff {
        try await get("v1/worktrees/\(worktreeID)/diff", path: path)
    }

    public func tree(worktreeID: String, path: String) async throws -> [TreeEntry] {
        try await get("v1/worktrees/\(worktreeID)/tree", path: path)
    }

    public func file(worktreeID: String, path: String) async throws -> FileContent {
        try await get("v1/worktrees/\(worktreeID)/file", path: path)
    }

    private func get<Value: Decodable>(_ endpoint: String, path: String? = nil, timeout: TimeInterval = gitTimeout)
        async throws -> Value
    {
        var url = server.appending(path: endpoint)
        if let path {
            // Encodes everything else too, because servers disagree on characters such as +.
            guard let query = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
                let full = URL(string: "\(url.absoluteString)?path=\(query)")
            else { throw ClientError.invalidResponse }
            url = full
        }
        return try await send(URLRequest(url: url, timeoutInterval: timeout))
    }

    private func send<Value: Decodable>(_ request: URLRequest) async throws -> Value {
        var request = request
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await transport(request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            // Git requests wait longer, so running out of time there most likely means slow git.
            let isSlow = error.code == .timedOut && request.timeoutInterval > Self.reachTimeout
            throw isSlow ? ClientError.server(.timedOut) : .offline
        }
        guard let response = response as? HTTPURLResponse else { throw ClientError.invalidResponse }
        guard let version = response.value(forHTTPHeaderField: API.versionHeader) else {
            // Tailscale answers by itself when the Mac app is not running.
            throw response.statusCode >= 500 ? ClientError.offline : ClientError.invalidResponse
        }
        guard let version = Int(version) else { throw ClientError.invalidResponse }
        guard version == API.version else {
            throw version < API.version ? ClientError.macOutdated : .phoneOutdated
        }
        guard response.statusCode == 200 else {
            let code = try? API.makeDecoder().decode(ErrorResponse.self, from: data).code
            throw code == .unauthorized ? ClientError.unpaired : .server(code ?? .internalError)
        }
        do {
            return try API.makeDecoder().decode(Value.self, from: data)
        } catch {
            throw ClientError.invalidResponse
        }
    }
}

private final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
