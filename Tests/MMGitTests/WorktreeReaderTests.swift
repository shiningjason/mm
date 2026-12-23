import Foundation
import MMCore
import MMTestSupport
import Testing

@testable import MMGit

@Suite struct WorktreeReaderTests {
    private func file(_ path: String, in repo: TestRepo) async throws -> FileDiff {
        try #require(try await repo.snapshot().files.first { $0.change.path == path })
    }

    @Test func combinesCommittedStagedUnstagedAndUntracked() async throws {
        let repo = try TestRepo()
        for name in ["committed", "staged", "unstaged", "same"] { try repo.write(name, "old\n") }
        try repo.commit("base")
        try repo.git("switch", "-q", "-c", "feature")
        try repo.write("committed", "new\n")
        try repo.commit("work")
        try repo.write("staged", "new\n")
        try repo.git("add", "staged")
        try repo.write("unstaged", "new\n")
        try repo.write("dir/untracked", "new\n")

        let files = try await repo.snapshot().files
        #expect(files.map(\.change.path).sorted() == ["committed", "dir/untracked", "staged", "unstaged"])
        let untracked = try #require(files.first { $0.change.path == "dir/untracked" })
        #expect(untracked.change.status == .added)
        #expect(untracked.hunks[0].lines.map(\.text) == ["new"])
    }

    @Test func reportsStatuses() async throws {
        let repo = try TestRepo()
        let body = (1...20).map { "line \($0)\n" }.joined()
        try repo.write("gone.txt", "bye\n")
        try repo.write("old.txt", body)
        try repo.write("mode.sh", "x\n")
        try repo.write("type", "x\n")
        try repo.commit("base")
        try repo.remove("gone.txt")
        try repo.remove("old.txt")
        try repo.write("renamed.txt", body)
        try repo.write("empty.txt", "")
        try repo.write("bin", Data([0, 1, 2]))
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.url.appending(path: "mode.sh").path)
        try repo.remove("type")
        try repo.link("type", to: "mode.sh")

        let changes = Dictionary(
            uniqueKeysWithValues: try await repo.snapshot().files.map { ($0.change.path, $0.change) })
        #expect(Set(changes.keys) == ["gone.txt", "renamed.txt", "empty.txt", "bin", "mode.sh", "type"])
        #expect(changes["gone.txt"]?.status == .deleted)
        #expect(changes["renamed.txt"]?.status == .renamed)
        #expect(changes["renamed.txt"]?.oldPath == "old.txt")
        #expect(changes["empty.txt"]?.status == .added)
        #expect(changes["bin"]?.kind == .binary)
        #expect(changes["mode.sh"]?.status == .modified)
        #expect(changes["type"]?.status == .modified)
    }

    @Test func handlesUnusualPaths() async throws {
        let repo = try TestRepo()
        try repo.commit()
        let names = ["有 空白.txt", "tab\there", "quote\"x", "line\nbreak", "-dash", "*.glob", "a -> b"]
        for name in names { try repo.write(name, "x\n") }
        #expect(Set(try await repo.snapshot().files.map(\.change.path)) == Set(names))
    }

    @Test func ignoresIgnoredFilesAndNestedRepos() async throws {
        let repo = try TestRepo()
        try repo.write(".gitignore", "*.log\n")
        try repo.commit()
        try repo.write("a.log", "x\n")
        try repo.git("worktree", "add", "-q", "nested", "-b", "nested")
        #expect(try await repo.snapshot().files.isEmpty)
    }

    @Test func showsConflictedFileOnce() async throws {
        let repo = try TestRepo()
        try repo.write("a.txt", "base\n")
        try repo.commit("base")
        try repo.git("switch", "-q", "-c", "feature")
        try repo.write("a.txt", "feature\n")
        try repo.commit("feature")
        try repo.git("switch", "-q", "main")
        try repo.write("a.txt", "main\n")
        try repo.commit("main")
        try repo.git("switch", "-q", "feature")
        try repo.git("merge", "-q", "main", allowFailure: true)

        let files = try await repo.snapshot().files
        #expect(files.count == 1)
        #expect(files[0].hunks[0].lines.contains { $0.text.hasPrefix("<<<<<<<") })
    }

    @Test func hidesSensitiveContent() async throws {
        let repo = try TestRepo()
        try repo.write("notes.txt", "TOKEN=1\nA=1\nB=2\nC=3\n")
        try repo.commit()
        try repo.write("app/.env", "SECRET=1\n")
        try repo.git("mv", "notes.txt", "server.key")
        let files = try await repo.snapshot().files
        #expect(files.count == 2)
        #expect(files.allSatisfy { $0.change.kind == .sensitive && $0.hunks.isEmpty })
    }

    @Test func fingerprintIgnoresMovedLinesButTracksContent() async throws {
        let repo = try TestRepo()
        let body = (1...40).map { "line \($0)\n" }.joined()
        try repo.write("a.txt", body)
        try repo.commit("base")
        try repo.git("switch", "-q", "-c", "feature")
        let edited = body.replacingOccurrences(of: "line 30\n", with: "changed\n")
        try repo.write("a.txt", edited)
        let first = try await file("a.txt", in: repo).change.fingerprint
        #expect(try await file("a.txt", in: repo).change.fingerprint == first)

        // Main adds a line at the top, so after merging only the position changes.
        try repo.commit("work")
        try repo.git("switch", "-q", "main")
        try repo.write("a.txt", "top\n" + body)
        try repo.commit("top")
        try repo.git("switch", "-q", "feature")
        try repo.git("merge", "-q", "--no-edit", "main")
        let moved = try await file("a.txt", in: repo)
        #expect(moved.change.fingerprint == first)

        try repo.write("a.txt", "top\n" + edited.replacingOccurrences(of: "changed", with: "again"))
        #expect(try await file("a.txt", in: repo).change.fingerprint != first)
    }

    @Test func fingerprintTracksBinaryAndMode() async throws {
        let repo = try TestRepo()
        try repo.commit()
        try repo.write("bin", Data([0, 1]))
        let first = try await file("bin", in: repo).change.fingerprint
        try repo.write("bin", Data([0, 2]))
        let second = try await file("bin", in: repo).change.fingerprint
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.url.appending(path: "bin").path)
        let third = try await file("bin", in: repo).change.fingerprint
        #expect(Set([first, second, third]).count == 3)
    }

    @Test func doesNotWriteToRepository() async throws {
        let repo = try TestRepo()
        try repo.write("a.txt", "a\n")
        try repo.commit()
        try repo.write("a.txt", "b\n")
        try repo.write("new.txt", "new\n")
        try repo.write("empty.txt", "")
        let before = try repo.gitDirectoryContents()
        _ = try await repo.snapshot()
        #expect(try repo.gitDirectoryContents() == before)
    }

    @Test func ignoresExternalDiffAndUserDiffConfig() async throws {
        let repo = try TestRepo()
        try repo.write("a.txt", "one\n\ntwo\n")
        try repo.commit()
        let marker = repo.sandbox.appending(path: "executed")
        for key in ["diff.external", "core.fsmonitor", "diff.evil.textconv", "diff.evil.command"] {
            try repo.git("config", key, "touch '\(marker.path)' #")
        }
        try repo.git("config", "diff.suppressBlankEmpty", "true")
        try repo.git("config", "diff.noprefix", "true")
        try repo.git("config", "color.ui", "always")
        try repo.write(".git/info/attributes", "*.txt diff=evil\n")
        try repo.write(".git/hooks/post-index-change", "#!/bin/sh\ntouch '\(marker.path)'\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: repo.url.appending(path: ".git/hooks/post-index-change").path)
        try repo.write("new.txt", "new\n")
        try repo.write("a.txt", "one\n\nTWO\n")
        let diff = try await file("a.txt", in: repo)
        #expect(diff.hunks[0].lines.map(\.kind) == [.context, .context, .removed, .added])
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test func unreadableFileDoesNotHideOthers() async throws {
        let repo = try TestRepo()
        try repo.write("tracked", "x\n")
        try repo.write("deleted", "x\n")
        try repo.commit()
        try repo.git("rm", "-q", "deleted")
        try repo.write("a.txt", "a\n")
        try repo.write("locked", "x\n")
        try repo.link("broken-link", to: "missing")
        for name in ["locked", "tracked"] {
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o200], ofItemAtPath: repo.url.appending(path: name).path)
        }
        let files = try await repo.snapshot().files
        #expect(files.map(\.change.path).sorted() == ["a.txt", "broken-link", "deleted", "locked", "tracked"])
        #expect(files.filter { $0.change.kind == .unreadable }.map(\.change.path) == ["locked", "tracked"])

        try repo.write("tracked", "changed again\n")
        let changed = try await repo.snapshot().files
        #expect(changed.filter { !files.contains($0) }.map(\.change.path) == ["tracked"])
    }

    @Test func reportsLastChange() async throws {
        let repo = try TestRepo()
        try repo.commit()
        try repo.write("a.txt", "a\n")
        let future = Date(timeIntervalSince1970: 4_000_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: future], ofItemAtPath: repo.url.appending(path: "a.txt").path)
        #expect(try await repo.snapshot().lastChanged == future)
    }
}
