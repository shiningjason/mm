import Foundation
import MMCore

public enum FileAccessError: Error, Equatable {
    /// Missing, forbidden and out-of-scope paths all return this, so callers cannot tell them apart.
    case notFound
}

/// Browses a single worktree. Serves only files that are tracked, or untracked but not ignored.
public struct WorktreeFiles: Sendable {
    static let maxFileSize = 2 * 1024 * 1024

    private let git: GitRunner

    public init(git: GitRunner) {
        self.git = git
    }

    public func entries(in directory: String, of worktree: URL) async throws -> [TreeEntry] {
        if !directory.isEmpty, !Self.isSafe(directory) { throw FileAccessError.notFound }
        let prefix = directory.isEmpty ? "" : directory + "/"
        var entries: [String: TreeEntry] = [:]
        for path in try await listed(directory, in: worktree) where path.hasPrefix(prefix) {
            let parts = path.dropFirst(prefix.count).split(separator: "/", maxSplits: 1)
            guard let first = parts.first else { continue }
            let name = String(first)
            guard entries[name] == nil else { continue }
            // Skip files that are deleted but still in the index, and submodules, which are directories on disk.
            guard let type = Self.type(of: worktree.appending(path: path).path),
                type != .typeDirectory
            else { continue }
            let kind: TreeEntry.Kind =
                parts.count > 1
                ? .directory : type == .typeSymbolicLink ? .symlink : .file
            entries[name] = TreeEntry(name: name, path: prefix + name, kind: kind)
        }
        if entries.isEmpty, !directory.isEmpty { throw FileAccessError.notFound }
        return entries.values.sorted {
            if ($0.kind == .directory) != ($1.kind == .directory) { return $0.kind == .directory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func content(of path: String, in worktree: URL) async throws -> FileContent {
        guard Self.isSafe(path), try await isListed(path, in: worktree) else {
            throw FileAccessError.notFound
        }
        // Open first, then check the real path, so that swapping a symlink in between has no effect.
        let descriptor = open(worktree.appending(path: path).path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw FileAccessError.notFound }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)

        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            let root = Self.realPath(worktree.path),
            let actual = Self.path(of: descriptor), actual.hasPrefix(root + "/")
        else { throw FileAccessError.notFound }

        let resolved = String(actual.dropFirst(root.count + 1))
        if resolved != path {
            guard Self.isSafe(resolved), try await isListed(resolved, in: worktree) else {
                throw FileAccessError.notFound
            }
        }
        if SensitivePath.matches(path) || SensitivePath.matches(resolved) {
            return FileContent(path: path, kind: .sensitive, text: nil)
        }
        let data = try handle.read(upToCount: Self.maxFileSize + 1) ?? Data()
        if data.count > Self.maxFileSize { return FileContent(path: path, kind: .tooLarge, text: nil) }
        if data.prefix(8000).contains(0) { return FileContent(path: path, kind: .binary, text: nil) }
        return FileContent(path: path, kind: .text, text: String(decoding: data, as: UTF8.self))
    }

    private func isListed(_ path: String, in worktree: URL) async throws -> Bool {
        try await listed(path, in: worktree).contains(path)
    }

    private func listed(_ path: String, in worktree: URL) async throws -> Set<String> {
        let arguments = ["ls-files", "-z", "--cached", "--others", "--exclude-standard", "--"]
        let output = try await git.run(arguments + (path.isEmpty ? [] : [path]), in: worktree)
        return Set(output.records.filter { !$0.hasSuffix("/") })
    }

    private static func isSafe(_ path: String) -> Bool {
        guard !path.isEmpty, !path.utf8.contains(0) else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".." && $0.lowercased() != ".git"
        }
    }

    private static func type(of path: String) -> FileAttributeType? {
        try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType
    }

    static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func path(of descriptor: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
