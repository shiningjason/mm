import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import MMCore
import MMServer
import Testing

@Suite struct AccessScenarioTests {
    @Test func strangersCannotReadAnything() async throws {
        let mac = try Harness()
        try await mac.run { client in
            let token = try await client.pair(with: mac.codes)
            let worktree = try #require(await client.firstWorktree(token: token))
            for uri in [
                "/v1/worktrees", "\(worktree)/changes", "\(worktree)/diff?path=a.txt", "\(worktree)/tree",
                "\(worktree)/file?path=a.txt",
            ] {
                for wrong in [nil, "", token + "x"] {
                    #expect(try await client.send(uri, token: wrong).status == .unauthorized, "\(uri)")
                }
                // Public Funnel traffic has no Tailscale user.
                #expect(try await client.send(uri, token: token, login: nil).status == .forbidden, "\(uri)")
            }
        }
    }

    @Test func pairingCodeCannotBeAbused() async throws {
        let mac = try Harness()
        try await mac.run { client in
            let used = await mac.codes.issue()
            #expect(try await client.requestPairing(used).status == .ok)
            #expect(try await client.requestPairing(used).status == .forbidden)

            let expired = await mac.codes.issue()
            mac.clock.advance(by: PairingCodes.lifetime)
            #expect(try await client.requestPairing(expired).status == .forbidden)

            let replaced = await mac.codes.issue()
            let guessed = await mac.codes.issue()
            #expect(try await client.requestPairing(replaced).status == .forbidden)
            for _ in 0..<5 { _ = try await client.requestPairing("guess") }
            #expect(try await client.requestPairing(guessed).status == .forbidden)
        }
        #expect(await mac.devices.devices.count == 1)
    }

    @Test func revokedPhoneLosesAccessAtOnce() async throws {
        let mac = try Harness()
        try await mac.run { client in
            let lost = try await client.pair(with: mac.codes)
            let lostID = try #require(await mac.devices.devices.first).id
            let kept = try await client.pair(with: mac.codes)
            try await mac.devices.revoke(id: lostID)
            #expect(try await client.send("/v1/worktrees", token: lost).status == .unauthorized)
            #expect(try await client.send("/v1/worktrees", token: kept).status == .ok)
        }
    }

    @Test func excludedRepoClosesAtOnce() async throws {
        let mac = try Harness()
        try mac.repo.git("worktree", "add", "-q", "../linked", "-b", "linked")
        try await mac.run { client in
            let token = try await client.pair(with: mac.codes)
            let worktree = try #require(await client.firstWorktree(token: token))
            #expect(try await client.send("\(worktree)/diff?path=a.txt", token: token).status == .notFound)
            let repoID = try #require(await mac.library.refresh().worktrees.first).summary.repoID
            await mac.library.update(LibraryConfiguration(roots: [mac.work], excludedRepoIDs: [repoID]))
            #expect(try await client.send("\(worktree)/file?path=a.txt", token: token).status == .notFound)
            #expect(try await client.firstWorktree(token: token) == nil)
        }
    }

    @Test func phoneCannotReachPrivateFiles() async throws {
        let mac = try Harness()
        try mac.repo.write("outside.txt", "hunter2\n", in: mac.repo.sandbox)
        try mac.repo.write(".env", "PASSWORD=hunter2\n")
        try await mac.run { client in
            let token = try await client.pair(with: mac.codes)
            let worktree = try #require(await client.firstWorktree(token: token))
            for uri in [
                "\(worktree)/file?path=..%2F..%2Foutside.txt", "\(worktree)/file?path=%2Fetc%2Fhosts",
                "\(worktree)/file?path=.git%2Fconfig", "\(worktree)/tree?path=..", "/v1/worktrees/..%2F..%2Fetc/tree",
            ] {
                let response = try await client.send(uri, token: token)
                #expect(response.status == .notFound, "\(uri)")
                #expect(!String(buffer: response.body).contains(mac.repo.sandbox.path))
            }
            for uri in ["changes", "diff?path=.env", "file?path=.env"] {
                let response = try await client.send("\(worktree)/\(uri)", token: token)
                #expect(response.status == .ok)
                #expect(!String(buffer: response.body).contains("hunter2"))
            }
        }
    }

    @Test func serverStaysLocalAndUncached() async throws {
        let mac = try Harness()
        let application = mac.server.makeApplication(port: 8787)
        #expect(application.configuration.address == .hostname("127.0.0.1", port: 8787))
        try await mac.run { client in
            let token = try await client.pair(with: mac.codes)
            let version = try #require(HTTPField.Name(API.versionHeader))
            for token in [token, "wrong"] {
                let response = try await client.send("/v1/worktrees", token: token)
                #expect(response.headers[.cacheControl] == "no-store")
                #expect(response.headers[version] == String(API.version))
            }
        }
    }
}
