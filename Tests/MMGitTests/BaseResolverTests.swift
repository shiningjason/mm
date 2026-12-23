import Foundation
import MMTestSupport
import Testing

@testable import MMGit

@Suite struct BaseResolverTests {
    @Test func picksNearestCandidate() async throws {
        let repo = try TestRepo()
        try repo.commit("one")
        try repo.git("update-ref", "refs/remotes/origin/main", "HEAD")
        try repo.commit("two")
        let local = try repo.git("rev-parse", "HEAD")
        try repo.git("switch", "-q", "-c", "feature")
        try repo.commit("work")
        #expect(try await repo.snapshot().base == DiffBase(name: "main", object: local))
    }

    @Test func onMainComparesWithOrigin() async throws {
        let repo = try TestRepo()
        try repo.commit("pushed")
        let pushed = try repo.git("rev-parse", "HEAD")
        try repo.git("update-ref", "refs/remotes/origin/main", "HEAD")
        try repo.write("a.txt", "a\n")
        try repo.commit("unpushed")
        let snapshot = try await repo.snapshot()
        #expect(snapshot.base == DiffBase(name: "origin/main", object: pushed))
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
        #expect(try await repo.snapshot().base == DiffBase(name: "origin/trunk", object: base))
        #expect(try await repo.snapshot(mainBranch: "develop").base == DiffBase(name: "develop", object: base))
        for name in ["origin/trunk", "deleted"] {
            #expect(try await repo.snapshot(mainBranch: name).base == DiffBase(name: "origin/trunk", object: base))
        }
        try repo.git("update-ref", "refs/remotes/upstream/main", base)
        let upstream = try await repo.snapshot(mainBranch: "upstream/main").base
        #expect(upstream == DiffBase(name: "upstream/main", object: base))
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
