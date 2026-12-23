import Foundation
import MMTestSupport
import Testing

@testable import MMGit

@Suite struct RepoScannerTests {
    private let scanner = RepoScanner(git: GitRunner())

    private func makeRepo(_ path: String, in repo: TestRepo) throws -> URL {
        let url = repo.sandbox.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try repo.git("init", "-q", "-b", "main", in: url)
        try repo.commit(in: url)
        return url
    }

    @Test func findsProjectsAndExternalWorktrees() async throws {
        let repo = try TestRepo("work/one")
        try repo.commit()
        _ = try makeRepo("work/group/two", in: repo)
        _ = try makeRepo("work/node_modules/dep", in: repo)
        _ = try makeRepo("work/one/nested", in: repo)
        try repo.git("worktree", "add", "-q", "../../elsewhere", "-b", "feature")
        try repo.git("worktree", "add", "-q", "--detach", "../../detached")

        let result = await scanner.scan(roots: [repo.sandbox.appending(path: "work")])
        #expect(result.failures.isEmpty)
        #expect(result.worktrees.map(\.summary.name).sorted() == ["detached", "elsewhere", "one", "two"])
        let external = try #require(result.worktrees.first { $0.summary.name == "elsewhere" })
        #expect(external.summary.repoName == "one")
        #expect(external.summary.branch == "feature")
        let detached = try #require(result.worktrees.first { $0.summary.name == "detached" })
        #expect(detached.summary.branch == nil)
    }

    @Test func linkedWorktreeDoesNotOpenMainRepo() async throws {
        let repo = try TestRepo("private")
        try repo.commit()
        try repo.git("worktree", "add", "-q", "../open/linked", "-b", "a")
        try repo.git("worktree", "add", "-q", "../other", "-b", "b")
        let result = await scanner.scan(roots: [repo.sandbox.appending(path: "open")])
        #expect(result.worktrees.map(\.summary.name) == ["linked"])
    }

    @Test func doesNotFollowSymlinks() async throws {
        let repo = try TestRepo("outside/repo")
        try repo.commit()
        let root = repo.sandbox.appending(path: "root")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "alias"), withDestinationURL: repo.url)
        #expect(await scanner.scan(roots: [root]).worktrees.isEmpty)
        #expect(await scanner.scan(roots: [root.appending(path: "alias")]).worktrees.count == 1)
    }

    @Test func skipsDeletedWorktreesAndReportsBrokenProjects() async throws {
        let repo = try TestRepo("work/one")
        try repo.commit()
        try repo.git("worktree", "add", "-q", "../gone", "-b", "a")
        try FileManager.default.removeItem(at: repo.sandbox.appending(path: "work/gone"))
        try repo.write("work/broken/.git", "gitdir: /nonexistent\n", in: repo.sandbox)
        let result = await scanner.scan(roots: [repo.sandbox.appending(path: "work")])
        #expect(result.worktrees.map(\.summary.name) == ["one"])
        #expect(result.failures.count == 1)
    }
}
