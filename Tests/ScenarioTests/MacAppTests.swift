import Foundation
import MMHost
import MMServer
import Testing

/// The Mac app's models with real settings files and repos, but without Tailscale.
@MainActor @Suite struct MacAppTests {
    private let harness: Harness

    init() throws { harness = try Harness() }

    private func makeMac(tailscale: TailscaleStatus = .notRunning) -> MacModel {
        MacModel(
            directory: harness.state, now: { [clock = harness.clock] in clock.now }, checkTailscale: { _ in tailscale })
    }

    @Test func choicesAboutProjectsSurviveARestart() async throws {
        let projects = try #require(makeMac().projects)
        let missing = harness.repo.sandbox.appending(path: "missing")
        await projects.addFolders([harness.work, missing])
        #expect(projects.folders.map(\.isReadable) == [true, false])
        let project = try #require(projects.projects.first)
        #expect(project.name == "repo")
        #expect(project.isOpen)
        await projects.setOpen(project, to: false)
        await projects.setMainBranch(of: project, to: " develop ")

        let reopened = try #require(makeMac().projects)
        await reopened.scan()
        let saved = try #require(reopened.projects.first)
        #expect(!saved.isOpen)
        #expect(saved.mainBranch == "develop")
        await reopened.removeFolder(try #require(reopened.folders.first))
        #expect(reopened.projects.isEmpty)
    }

    /// Replacing damaged settings would unpair every phone and could open excluded projects.
    @Test func damagedSettingsAreNotReplaced() throws {
        let file = harness.state.appending(path: "library.json")
        try harness.repo.write("state/library.json", "{", in: harness.repo.sandbox)
        let mac = makeMac()
        guard case .settingsUnreadable = mac.problem else {
            Issue.record("The damaged file was not reported")
            return
        }
        #expect(mac.projects == nil)
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }

    @Test func pairingCodeIsHiddenOnceExpired() async throws {
        let mac = makeMac(tailscale: .ready(try #require(URL(string: "https://mac.tail0.ts.net"))))
        await mac.refresh()
        await mac.startPairing()
        #expect(mac.pairing != nil)
        harness.clock.advance(by: PairingCodes.lifetime)
        await mac.watchPairing()
        #expect(mac.pairing == nil)
    }

    @Test func pairingIsBlockedWhileTheServerIsPublic() async {
        let mac = makeMac(tailscale: .publicFunnel)
        await mac.refresh()
        await mac.startPairing()
        #expect(!mac.canPair)
        #expect(mac.pairing == nil)
    }
}
