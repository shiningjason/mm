import Foundation
import MMGit
import MMTestSupport
import Testing

@Suite struct BaseResolverTests {
    private func comparison(of repo: TestRepo, mainBranch: String? = nil) async throws -> [String?] {
        let base = try await repo.snapshot(mainBranch: mainBranch).base
        return [base.name, base.object]
    }

    @Test func picksNearestCandidate() async throws {
        let repo = try TestRepo()
        try repo.commit("one")
        try repo.git("update-ref", "refs/remotes/origin/main", "HEAD")
        try repo.commit("two")
        let local = try repo.git("rev-parse", "HEAD")
        try repo.git("switch", "-q", "-c", "feature")
        try repo.commit("work")
        #expect(try await comparison(of: repo) == ["main", local])
    }

    @Test func onMainComparesWithOrigin() async throws {
        let repo = try TestRepo()
        try repo.commit("pushed")
        let pushed = try repo.git("rev-parse", "HEAD")
        try repo.git("update-ref", "refs/remotes/origin/main", "HEAD")
        try repo.write("a.txt", "a\n")
        try repo.commit("unpushed")
        let snapshot = try await repo.snapshot()
        #expect(snapshot.base.name == "origin/main")
        #expect(snapshot.base.object == pushed)
        #expect(snapshot.files.map(\.change.path) == ["a.txt"])
    }

    @Test func honorsOverrideAndOriginHead() async throws {
        let repo = try TestRepo()
        try repo.commit("base")
        let base = try repo.git("rev-parse", "HEAD")
        try repo.git("branch", "develop")
        try repo.git("update-ref", "refs/remotes/origin/trunk", "HEAD")
        try repo.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/trunk")
        try repo.commit("work")
        #expect(try await comparison(of: repo) == ["origin/trunk", base])
        #expect(try await comparison(of: repo, mainBranch: "develop") == ["develop", base])
        for name in ["origin/trunk", "deleted"] {
            #expect(try await comparison(of: repo, mainBranch: name) == ["origin/trunk", base])
        }
        try repo.git("update-ref", "refs/remotes/upstream/main", base)
        #expect(try await comparison(of: repo, mainBranch: "upstream/main") == ["upstream/main", base])
    }

    @Test func worksOnDetachedHeadAndEmptyRepo() async throws {
        let repo = try TestRepo()
        try repo.write("new.txt", "x\n")
        let empty = try await repo.snapshot()
        #expect(empty.base.name == nil)
        #expect(empty.files.map(\.change.path) == ["new.txt"])

        try repo.commit("base")
        try repo.git("switch", "-q", "--detach")
        try repo.write("new.txt", "y\n")
        try repo.commit("work")
        let detached = try await repo.snapshot()
        #expect(detached.base.name == "main")
        #expect(detached.files.count == 1)
    }
}
