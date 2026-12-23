import CryptoKit
import Foundation
import MMCore

public struct WorktreeSnapshot: Sendable, Equatable {
    public var base: DiffBase
    public var files: [FileDiff]
    /// The later of the last commit time and the newest modification time among changed files.
    public var lastChanged: Date?
}

/// Compares the base with the current working tree without writing to the repo.
public struct WorktreeReader: Sendable {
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
        async let index = temporaryIndex(for: worktree, in: scratch.url)
        async let commitDate = lastCommitDate(worktree)
        let base = try await resolvedBase
        let files = try await files(in: worktree, base: base.object, index: try await index)
        return WorktreeSnapshot(
            base: base, files: files,
            lastChanged: Self.lastChanged(worktree, files: files, commitDate: try await commitDate))
    }

    private func files(in worktree: URL, base: String, index: URL) async throws -> [FileDiff] {
        let environment = ["GIT_INDEX_FILE": index.path]
        let diff = [
            "diff", "--patch-with-raw", "-z", "--full-index", "--no-color",
            "--no-relative", "--ignore-submodules=dirty", "--submodule=short",
            "--unified=3", "--inter-hunk-context=0", "--diff-algorithm=myers",
            "--find-renames=50%", "-l1000",
            base, "--",
        ]
        do {
            let output = try await git.run(diff, in: worktree, environment: environment)
            return try Self.parse(output.stdout, key: fingerprintKey)
        } catch let error as CommandError {
            // One file without read permission makes the whole diff fail, so list such files by name only.
            guard case .failed = error else { throw error }
            let changed = try await git.run(
                ["diff-index", "--raw", "-z", "--ignore-submodules=dirty", base, "--"],
                in: worktree, environment: environment)
            var rest = changed.stdout[...]
            let unreadable = try Self.parseEntries(&rest).filter {
                $0.status != "D" && !Self.isReadable(worktree.appending(path: $0.path))
            }
            guard !unreadable.isEmpty else { throw error }
            // Make git skip these files: drop added ones from the index copy, and mark the others as unchanged.
            // The paths go through stdin, because thousands would not fit on a command line.
            for (option, isAdded) in [("--force-remove", true), ("--assume-unchanged", false)] {
                let paths = unreadable.filter { ($0.status == "A") == isAdded }.map { $0.path + "\0" }
                try await git.run(
                    ["update-index", option, "-z", "--stdin"],
                    in: worktree, environment: environment, input: Data(paths.joined().utf8))
            }
            let paths = Set(unreadable.map(\.path))
            let output = try await git.run(diff, in: worktree, environment: environment)
            return try Self.parse(output.stdout, key: fingerprintKey).filter { !paths.contains($0.change.path) }
                + unreadable.map { Self.unreadableFile($0, in: worktree, key: fingerprintKey) }
        }
    }

    /// Copies the index and registers untracked files as empty, so that `git diff` includes them.
    /// `--index-info` writes only to this copy and creates no objects in the repo.
    private func temporaryIndex(for worktree: URL, in directory: URL) async throws -> URL {
        let copy = directory.appending(path: "index")
        let location = try await git.run(["rev-parse", "--git-path", "index"], in: worktree).text
        let original = URL(fileURLWithPath: location, relativeTo: worktree)
        if FileManager.default.fileExists(atPath: original.path) {
            try FileManager.default.copyItem(at: original, to: copy)
        }
        let environment = ["GIT_INDEX_FILE": copy.path]

        // Entries ending in / are nested repos, such as agent worktrees kept inside the repo.
        let untracked = try await git.run(
            ["ls-files", "-z", "--others", "--exclude-standard"],
            in: worktree, environment: environment
        ).records.filter { !$0.hasSuffix("/") }
        // Collapse conflicted files into one entry so the diff shows what is in the working tree.
        let unmerged = Set(
            try await git.run(
                ["ls-files", "-z", "--unmerged"], in: worktree, environment: environment
            ).records.compactMap { $0.split(separator: "\t", maxSplits: 1).last.map(String.init) })
        guard !untracked.isEmpty || !unmerged.isEmpty else { return copy }

        let emptyBlob = try await git.run(
            ["hash-object", "-t", "blob", "--stdin"], in: worktree, input: Data()
        ).text
        let zero = String(repeating: "0", count: emptyBlob.count)
        var input = Data()
        for path in unmerged.sorted() {
            input.append(Data("0 \(zero)\t\(path)\0".utf8))
        }
        for path in unmerged.sorted() + untracked {
            input.append(Data("100644 \(emptyBlob)\t\(path)\0".utf8))
        }
        try await git.run(
            ["update-index", "-z", "--index-info"],
            in: worktree, environment: environment, input: input)
        return copy
    }

    private static func isReadable(_ file: URL) -> Bool {
        // Git reads the link itself, so a broken symlink is fine.
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil { return true }
        return FileManager.default.isReadableFile(atPath: file.path)
    }

    private func lastCommitDate(_ worktree: URL) async throws -> Date? {
        let commit = try await git.run(["log", "-1", "--format=%ct"], in: worktree, allowedStatuses: [0, 128])
        return Double(commit.text).map { Date(timeIntervalSince1970: $0) }
    }

    private static func lastChanged(_ worktree: URL, files: [FileDiff], commitDate: Date?) -> Date? {
        var dates = commitDate.map { [$0] } ?? []
        for file in files {
            let path = worktree.appending(path: file.change.path).path
            let attributes = try? FileManager.default.attributesOfItem(atPath: path)
            if let date = attributes?[.modificationDate] as? Date { dates.append(date) }
        }
        return dates.max()
    }
}

// MARK: - Parsing

extension WorktreeReader {
    private struct RawEntry {
        var oldMode: String
        var newMode: String
        var status: Character
        var oldPath: String?
        var path: String
    }

    /// Reads NUL-separated raw records and leaves whatever follows them in `rest`.
    private static func parseEntries(_ rest: inout Data) throws -> [RawEntry] {
        func nextField() throws -> String {
            guard let end = rest.firstIndex(of: 0) else {
                throw CommandError.unexpectedOutput("raw diff 缺少 NUL")
            }
            defer { rest = rest[rest.index(after: end)...] }
            return String(decoding: rest[..<end], as: UTF8.self)
        }

        var entries: [RawEntry] = []
        while rest.first == UInt8(ascii: ":") {
            let fields = try nextField().dropFirst().split(separator: " ")
            guard fields.count == 5, let status = fields[4].first else {
                throw CommandError.unexpectedOutput("raw diff 欄位數不符")
            }
            let first = try nextField()
            let second = status == "R" ? try nextField() : nil
            entries.append(
                RawEntry(
                    oldMode: String(fields[0]), newMode: String(fields[1]), status: status,
                    oldPath: second == nil ? nil : first, path: second ?? first))
        }
        return entries
    }

    /// `--patch-with-raw -z` prints raw records, then one more NUL, then the patch.
    /// Both use the same order, so files are matched by position instead of parsing patch paths.
    private static func parse(_ data: Data, key: SymmetricKey) throws -> [FileDiff] {
        var rest = data[...]
        let entries = try parseEntries(&rest)
        if rest.first == 0 { rest = rest.dropFirst() }

        var sections = PatchParser.parse(Data(rest))[...]
        var files: [FileDiff] = []
        for entry in entries {
            // For a type change, git prints two sections: a deletion and an addition.
            let count = entry.status == "T" ? 2 : 1
            guard sections.count >= count else {
                throw CommandError.unexpectedOutput("patch 段落數不符")
            }
            files.append(fileDiff(entry, sections: Array(sections.prefix(count)), key: key))
            sections = sections.dropFirst(count)
        }
        guard sections.isEmpty else { throw CommandError.unexpectedOutput("patch 段落數不符") }
        return files
    }

    /// The content is unknown, so its size and date tell whether the file changed since it was reviewed.
    private static func unreadableFile(_ entry: RawEntry, in worktree: URL, key: SymmetricKey) -> FileDiff {
        let attributes = try? FileManager.default.attributesOfItem(
            atPath: worktree.appending(path: entry.path).path)
        let size = attributes?[.size] as? Int ?? 0
        let date = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        var file = fileDiff(entry, sections: [], stamp: "\(size) \(date)", key: key)
        file.change.kind = .unreadable
        return file
    }

    private static func fileDiff(
        _ entry: RawEntry, sections: [PatchSection], stamp: String? = nil, key: SymmetricKey
    ) -> FileDiff {
        let status: ChangeStatus =
            switch entry.status {
            case "A": .added
            case "D": .deleted
            case "R": .renamed
            default: .modified
            }
        let isBinary = sections.contains(where: \.isBinary)
        let isSensitive =
            SensitivePath.matches(entry.path)
            || entry.oldPath.map(SensitivePath.matches) == true

        var hmac = HMAC<SHA256>(key: key)
        func add(_ data: Data) {
            withUnsafeBytes(of: UInt64(data.count).littleEndian) { hmac.update(data: $0) }
            hmac.update(data: data)
        }
        for field in [status.rawValue, entry.oldPath ?? "", entry.path, entry.oldMode, entry.newMode] {
            add(Data(field.utf8))
        }
        for section in sections {
            add(section.isBinary ? Data(section.blobs.utf8) : section.rawBody)
        }
        if let stamp { add(Data(stamp.utf8)) }
        let fingerprint = hmac.finalize().map { String(format: "%02x", $0) }.joined()

        return FileDiff(
            change: FileChange(
                path: entry.path, oldPath: entry.oldPath, status: status,
                kind: isSensitive ? .sensitive : isBinary ? .binary : .text,
                additions: sections.reduce(0) { $0 + $1.additions },
                deletions: sections.reduce(0) { $0 + $1.deletions },
                fingerprint: fingerprint),
            hunks: isSensitive ? [] : sections.flatMap(\.hunks))
    }
}
