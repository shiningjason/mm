import CryptoKit
import Foundation
import MMCore

/// Compares the base with the current working tree without writing to the repo.
public struct WorktreeReader: Sendable {
    /// A copy of the worktree's index that git may change.
    private struct ScratchIndex {
        let file: URL
        var environment: [String: String] { ["GIT_INDEX_FILE": file.path] }
    }

    private static let diffArguments = [
        "diff", "--patch-with-raw", "-z", "--full-index", "--no-color",
        "--no-relative", "--ignore-submodules=dirty", "--submodule=short",
        "--unified=3", "--inter-hunk-context=0", "--diff-algorithm=myers",
        "--find-renames=50%", "-l1000",
    ]

    private let git: GitRunner
    private let fingerprintKey: SymmetricKey

    public init(git: GitRunner, fingerprintKey: SymmetricKey) {
        self.git = git
        self.fingerprintKey = fingerprintKey
    }

    public func snapshot(of worktree: URL, mainBranch: String? = nil) async throws -> WorktreeSnapshot {
        let scratch = try TemporaryDirectory()
        defer { scratch.remove() }

        async let resolvedBase = BaseResolver(git: git, worktree: worktree).resolve(mainBranch: mainBranch)
        async let index = makeScratchIndex(for: worktree, in: scratch.url)
        async let commitDate = lastCommitDate(worktree)
        let base = try await resolvedBase
        let files = try await files(in: worktree, base: base.object, index: try await index)
        return WorktreeSnapshot(
            base: base, files: files,
            lastChanged: Self.lastChanged(worktree, files: files, commitDate: try await commitDate))
    }

    // MARK: - Files

    private func files(in worktree: URL, base: String, index: ScratchIndex) async throws -> [FileDiff] {
        do {
            return try await diff(worktree, base: base, index: index)
        } catch {
            guard case CommandError.failed = error else { throw error }
            // One file without read permission makes the whole diff fail, so list such files by name only.
            let unreadable = try await unreadableEntries(in: worktree, base: base, index: index)
            guard !unreadable.isEmpty else { throw error }
            try await hide(unreadable, in: worktree, index: index)
            let paths = Set(unreadable.map(\.path))
            return try await diff(worktree, base: base, index: index).filter { !paths.contains($0.change.path) }
                + unreadable.map { unreadableFile($0, in: worktree) }
        }
    }

    private func diff(_ worktree: URL, base: String, index: ScratchIndex) async throws -> [FileDiff] {
        let output = try await git.run(
            Self.diffArguments + [base, "--"], in: worktree, environment: index.environment)
        return try RawDiffParser.files(in: output.stdout).map {
            $0.entry.fileDiff(.sections($0.sections), key: fingerprintKey)
        }
    }

    private func unreadableEntries(
        in worktree: URL, base: String, index: ScratchIndex
    ) async throws -> [RawDiffEntry] {
        let changed = try await git.run(
            ["diff-index", "--raw", "-z", "--ignore-submodules=dirty", base, "--"],
            in: worktree, environment: index.environment)
        return try RawDiffParser.entries(in: changed.stdout).filter {
            $0.status != "D" && !Self.isReadable(worktree.appending(path: $0.path))
        }
    }

    /// Makes git skip these files: drops added ones from the index copy, and marks the others as unchanged.
    private func hide(_ entries: [RawDiffEntry], in worktree: URL, index: ScratchIndex) async throws {
        for (option, isAdded) in [("--force-remove", true), ("--assume-unchanged", false)] {
            // The paths go through stdin, because thousands would not fit on a command line.
            let paths = entries.filter { ($0.status == "A") == isAdded }.map { $0.path + "\0" }
            try await git.run(
                ["update-index", option, "-z", "--stdin"],
                in: worktree, environment: index.environment, input: Data(paths.joined().utf8))
        }
    }

    /// The content is unknown, so its size and date tell whether the file changed since it was reviewed.
    private func unreadableFile(_ entry: RawDiffEntry, in worktree: URL) -> FileDiff {
        // Missing attributes only make the stamp less precise.
        let attributes = try? FileManager.default.attributesOfItem(
            atPath: worktree.appending(path: entry.path).path)
        let size = attributes?[.size] as? Int ?? 0
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return entry.fileDiff(.unreadable(stamp: "\(size) \(date)"), key: fingerprintKey)
    }

    private static func isReadable(_ file: URL) -> Bool {
        // Git reads the link itself, so a broken symlink is fine.
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil { return true }
        return FileManager.default.isReadableFile(atPath: file.path)
    }

    // MARK: - Index

    /// Copies the index and registers untracked files as empty, so that `git diff` includes them.
    /// `--index-info` writes only to this copy and creates no objects in the repo.
    private func makeScratchIndex(for worktree: URL, in directory: URL) async throws -> ScratchIndex {
        let index = ScratchIndex(file: directory.appending(path: "index"))
        let location = try await git.run(["rev-parse", "--git-path", "index"], in: worktree).text
        let original = URL(fileURLWithPath: location, relativeTo: worktree)
        if FileManager.default.fileExists(atPath: original.path) {
            try FileManager.default.copyItem(at: original, to: index.file)
        }

        // Entries ending in / are nested repos, such as agent worktrees kept inside the repo.
        let untracked = try await git.run(
            ["ls-files", "-z", "--others", "--exclude-standard"],
            in: worktree, environment: index.environment
        ).records.filter { !$0.hasSuffix("/") }
        // Collapse conflicted files into one entry so the diff shows what is in the working tree.
        let unmerged = Set(
            try await git.run(
                ["ls-files", "-z", "--unmerged"], in: worktree, environment: index.environment
            ).records.compactMap { $0.split(separator: "\t", maxSplits: 1).last.map(String.init) })
        guard !untracked.isEmpty || !unmerged.isEmpty else { return index }

        let emptyBlob = try await git.run(
            ["hash-object", "-t", "blob", "--stdin"], in: worktree, input: Data()
        ).text
        let zero = String(repeating: "0", count: emptyBlob.count)
        let removed = unmerged.sorted().map { "0 \(zero)\t\($0)\0" }
        let added = (unmerged.sorted() + untracked).map { "100644 \(emptyBlob)\t\($0)\0" }
        try await git.run(
            ["update-index", "-z", "--index-info"],
            in: worktree, environment: index.environment, input: Data((removed + added).joined().utf8))
        return index
    }

    // MARK: - Dates

    private func lastCommitDate(_ worktree: URL) async throws -> Date? {
        let commit = try await git.run(["log", "-1", "--format=%ct"], in: worktree, allowedStatuses: [0, 128])
        return Double(commit.text).map { Date(timeIntervalSince1970: $0) }
    }

    private static func lastChanged(_ worktree: URL, files: [FileDiff], commitDate: Date?) -> Date? {
        var dates = commitDate.map { [$0] } ?? []
        for file in files {
            // Deleted files have no date.
            let attributes = try? FileManager.default.attributesOfItem(
                atPath: worktree.appending(path: file.change.path).path)
            if let date = attributes?[.modificationDate] as? Date { dates.append(date) }
        }
        return dates.max()
    }
}
