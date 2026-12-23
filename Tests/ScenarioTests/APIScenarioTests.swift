import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import MMCore
import MMServer
import Testing

@Suite struct APIScenarioTests {
    @Test func phoneStaysPairedAfterMacRestarts() async throws {
        let mac = try Harness()
        try mac.repo.write("a.txt", "new\n")
        let token = try await mac.run { try await $0.pair(with: mac.codes) }
        let fingerprint = try await firstFingerprint(mac, token: token)

        // Review progress on the phone depends on the fingerprint staying the same.
        #expect(try await firstFingerprint(Harness(repo: mac.repo), token: token) == fingerprint)

        let file = mac.state.appending(path: "devices.json")
        #expect(try !String(contentsOf: file, encoding: .utf8).contains(token))
        let mode = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        // A damaged file must stop the app rather than silently unpair every phone.
        try Data("{".utf8).write(to: file)
        #expect(throws: (any Error).self) { try Harness(repo: mac.repo) }
    }

    private func firstFingerprint(_ mac: Harness, token: String) async throws -> String? {
        try await mac.run { phone in
            let worktree = try #require(await phone.firstWorktree(token: token))
            let changes: ChangesResponse = try await phone.get("\(worktree)/changes", token: token)
            return changes.files.first?.fingerprint
        }
    }
}
