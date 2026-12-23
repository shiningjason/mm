import Foundation
import HummingbirdTesting
import MMClient
import MMCore
import MMServer
import Synchronization
import Testing

/// Keeps the phone's state in memory, because tests have no access to the keychain.
private final class MemoryStorage: PhoneStorage {
    private struct Content {
        var state: Data?
        var tokens: [String: String] = [:]
    }

    private let content = Mutex(Content())

    func loadState() -> Data? { content.withLock { $0.state } }
    func saveState(_ data: Data) { content.withLock { $0.state = data } }
    func token(forMac id: String) -> String? { content.withLock { $0.tokens[id] } }
    func setToken(_ token: String?, forMac id: String) { content.withLock { $0.tokens[id] = token } }
}

/// Stands in for Tailscale: maps tailnet names to local ports. A name without a port is offline.
private final class Tailnet: Sendable {
    private let ports = Mutex<[String: Int]>([:])

    func connect(_ name: String, to port: Int?) { ports.withLock { $0[name] = port } }

    @Sendable func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url, let host = url.host(), let port = ports.withLock({ $0[host] }),
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { throw URLError(.cannotFindHost) }
        (components.scheme, components.host, components.port) = ("http", "localhost", port)
        var request = request
        request.url = components.url
        request.setValue("me@example.com", forHTTPHeaderField: "Tailscale-User-Login")
        return try await APIClient.network(request)
    }
}

/// The phone app's models talking to real servers over HTTP.
@MainActor @Suite struct PhoneAppTests {
    private let tailnet = Tailnet()
    private let storage = MemoryStorage()

    private func makePhone() throws -> PhoneModel {
        try PhoneModel(storage: storage, transport: tailnet.send)
    }

    private func pair(_ phone: PhoneModel, with mac: Harness, named name: String = "mac") async throws {
        let server = try #require(URL(string: "https://\(name).tail0.ts.net"))
        let link = try #require(PairingLink(server: server, code: await mac.codes.issue()))
        try await phone.pair(with: link, deviceName: "iPhone")
    }

    /// Runs the Mac's server while the body runs, reachable as `<name>.tail0.ts.net`.
    private func serve(
        _ mac: Harness, as name: String = "mac", _ body: @escaping @Sendable @MainActor () async throws -> Void
    ) async throws {
        try await mac.server.makeApplication(port: 0).test(.live) { [tailnet] client in
            tailnet.connect("\(name).tail0.ts.net", to: client.port)
            try await body()
            tailnet.connect("\(name).tail0.ts.net", to: nil)
        }
    }

    private func lines(_ review: ReviewModel) -> [String] {
        review.rows.compactMap { if case .line(let line, _) = $0.content { line.text } else { nil } }
    }

    /// Smoke test of everything the phone reads, with a path that needs encoding.
    @Test func phoneShowsChangesAndFiles() async throws {
        let mac = try Harness()
        try mac.repo.write("dir/有 空白+&.txt", "new\n")
        try await serve(mac) {
            let phone = try makePhone()
            try await pair(phone, with: mac)
            let item = try #require(phone.items.first)
            let review = ReviewModel(phone: phone, itemID: item.id)
            let file = try #require(review.files.first)
            await review.loadDiff(of: file)
            #expect(lines(review) == ["new"])

            let client = phone.client(for: item.mac)
            let root = try await client.tree(worktreeID: item.summary.id, path: "")
            #expect(root.map(\.name) == ["dir", "a.txt"])
            #expect(try await client.file(worktreeID: item.summary.id, path: file.path).text == "new\n")
        }
    }

    @Test func reviewIsUndoneWhenTheAgentChangesAFile() async throws {
        let mac = try Harness()
        try mac.repo.write("src/one.swift", "let one = 1\n")
        try mac.repo.write("src/two.swift", "let two = 2\n")
        try await serve(mac) {
            let phone = try makePhone()
            try await pair(phone, with: mac)
            let item = try #require(phone.items.first)
            let review = ReviewModel(phone: phone, itemID: item.id)
            @MainActor func source() throws -> ChangeTree {
                let directories = review.tree.directories
                return try #require(directories.first)
            }

            review.toggle(try source())
            #expect(review.state(of: try source()) == .all)
            #expect(!review.isExpanded(try source()))
            #expect(phone.progress(of: item) == (2, 2))

            // The changed file is unchecked and visible again. The other one stays reviewed.
            try mac.repo.write("src/one.swift", "let one = 11\n")
            await review.refresh()
            let one = try #require(review.files.first)
            #expect(review.state(of: one) == .changedSinceReview)
            #expect(review.isExpanded(one))
            #expect(review.isExpanded(try source()))
            #expect(review.state(of: try source()) == .partial)

            // Changing back does not restore the review.
            try mac.repo.write("src/one.swift", "let one = 1\n")
            await review.refresh()
            #expect(review.state(of: try #require(review.files.first)) == .changedSinceReview)

            // A new file makes a finished directory unfinished.
            review.toggle(try source())
            #expect(review.state(of: try source()) == .all)
            try mac.repo.write("src/three.swift", "let three = 3\n")
            await review.refresh()
            #expect(review.state(of: try source()) == .partial)
        }
    }

    @Test func onlyTheVersionOnScreenIsMarked() async throws {
        let mac = try Harness()
        try mac.repo.write("a.txt", "first\n")
        try await serve(mac) {
            let phone = try makePhone()
            try await pair(phone, with: mac)
            let review = ReviewModel(phone: phone, itemID: try #require(phone.items.first).id)
            let shown = try #require(review.files.first)
            await review.loadDiff(of: shown)
            #expect(lines(review).contains("first"))

            // The agent edits the file while the user is reading it.
            try mac.repo.write("a.txt", "second\n")
            review.toggle(shown)
            await review.refresh()
            let current = try #require(review.files.first)
            #expect(review.state(of: current) == .changedSinceReview)
            #expect(lines(review).isEmpty)
        }
    }

    @Test func offlineMacDoesNotAffectOthersOrLoseProgress() async throws {
        let (first, second) = (try Harness(), try Harness())
        for mac in [first, second] { try mac.repo.write("a.txt", "new\n") }
        let phone = try makePhone()
        try await serve(first, as: "one") {
            try await pair(phone, with: first, named: "one")
            let item = try #require(phone.items.first)
            let review = ReviewModel(phone: phone, itemID: item.id)
            review.toggle(try #require(review.files.first))
        }
        try await serve(second, as: "two") {
            try await pair(phone, with: second, named: "two")
            await phone.refresh()
            let connections = phone.macs.map { phone.connections[$0.id] }
            #expect(connections == [.failed(.offline), .online])
        }
        // Reopening the app and reaching the Mac again shows the earlier progress.
        try await serve(first, as: "one") {
            let reopened = try makePhone()
            await reopened.refresh()
            let item = try #require(reopened.items.first)
            #expect(reopened.progress(of: item) == (1, 1))
        }
    }

    @Test func deletedWorktreeDisappears() async throws {
        let mac = try Harness()
        try mac.repo.git("worktree", "add", "-q", "../extra", "-b", "extra")
        let extra = mac.work.appending(path: "extra")
        try await serve(mac) {
            let phone = try makePhone()
            try await pair(phone, with: mac)
            let item = try #require(phone.items.first { $0.summary.name == "extra" })
            try FileManager.default.removeItem(at: extra)
            await phone.refresh(item)
            #expect(phone.item(item.id) == nil)
            #expect(phone.items.count == 1)
        }
    }

    @Test func pairingAgainAfterRevocationKeepsProgress() async throws {
        let mac = try Harness()
        try mac.repo.write("a.txt", "new\n")
        try await serve(mac) {
            let phone = try makePhone()
            try await pair(phone, with: mac)
            let review = ReviewModel(phone: phone, itemID: try #require(phone.items.first).id)
            review.toggle(try #require(review.files.first))

            try await mac.devices.revoke(id: try #require(await mac.devices.devices.first).id)
            await phone.refresh()
            #expect(phone.connections.values.first == .failed(.unpaired))

            try await pair(phone, with: mac)
            #expect(phone.macs.count == 1)
            #expect(phone.progress(of: try #require(phone.items.first)) == (1, 1))
        }
    }
}
