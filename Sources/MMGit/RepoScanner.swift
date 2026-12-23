import CryptoKit
import Foundation
import MMCore

public struct OpenWorktree: Sendable, Equatable {
    public var summary: WorktreeSummary
    public var url: URL
}

public struct ScanResult: Sendable, Equatable {
    public var worktrees: [OpenWorktree] = []
    /// Paths of projects that could not be read. They do not affect other projects.
    public var failures: [String] = []
    /// Opened directories that are missing or that macOS does not let the app read.
    public var unreadableRoots: [URL] = []
}

/// Finds git projects and worktrees under the directories the user has opened.
public struct RepoScanner: Sendable {
    private static let skipped: Set<String> = ["node_modules", "Pods", "DerivedData"]

    private let git: GitRunner

    public init(git: GitRunner) {
        self.git = git
    }

    public func scan(roots: [URL]) async -> ScanResult {
        var projects = Set<String>()
        var result = ScanResult()
        for root in roots {
            if (try? FileManager.default.contentsOfDirectory(atPath: root.path)) == nil {
                result.unreadableRoots.append(root)
            } else {
                projects.formUnion(Self.projects(under: root))
            }
        }

        var found: [String: OpenWorktree] = [:]
        await withTaskGroup(of: (String, [OpenWorktree]?).self) { group in
            for project in projects {
                group.addTask { (project, try? await worktrees(of: URL(fileURLWithPath: project))) }
            }
            for await (project, worktrees) in group {
                guard let worktrees else {
                    result.failures.append(project)
                    continue
                }
                for worktree in worktrees { found[worktree.summary.id] = worktree }
            }
        }
        result.failures.sort()
        result.worktrees = found.values.sorted { $0.url.path < $1.url.path }
        return result
    }

    /// Does not follow symlinks or enter found projects, hidden directories or dependency directories.
    private static func projects(under root: URL) -> [String] {
        guard let start = WorktreeFiles.realPath(root.path) else { return [] }
        var projects: [String] = []
        var pending = [URL(fileURLWithPath: start, isDirectory: true)]
        while let directory = pending.popLast() {
            if FileManager.default.fileExists(atPath: directory.appending(path: ".git").path) {
                projects.append(directory.path)
                continue
            }
            let children =
                (try? FileManager.default.contentsOfDirectory(
                    at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles, .skipsPackageDescendants])) ?? []
            for child in children where !skipped.contains(child.lastPathComponent) {
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                if values?.isDirectory == true, values?.isSymbolicLink != true { pending.append(child) }
            }
        }
        return projects
    }

    private func worktrees(of project: URL) async throws -> [OpenWorktree] {
        let paths = try await git.run(
            ["rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir"], in: project
        ).text.split(separator: "\n").map(String.init)
        guard paths.count == 2, let common = WorktreeFiles.realPath(paths[1]) else {
            throw CommandError.unexpectedOutput("rev-parse")
        }
        // If these differ, this is a linked worktree. Its main repo may be out of scope, so open only itself.
        let isLinked = WorktreeFiles.realPath(paths[0]) != common
        let commonURL = URL(fileURLWithPath: common)
        let repoName =
            commonURL.lastPathComponent.hasPrefix(".")
            ? commonURL.deletingLastPathComponent().lastPathComponent
            : commonURL.lastPathComponent
        let own = WorktreeFiles.realPath(project.path)

        let listing = try await git.run(["worktree", "list", "--porcelain", "-z"], in: project)
        return Self.parseWorktreeList(listing.stdout).compactMap { item in
            guard let path = WorktreeFiles.realPath(item.path), !isLinked || path == own else { return nil }
            let url = URL(fileURLWithPath: path, isDirectory: true)
            return OpenWorktree(
                summary: WorktreeSummary(
                    id: Self.identifier(path), repoID: Self.identifier(common),
                    repoName: repoName, name: url.lastPathComponent, branch: item.branch),
                url: url)
        }
    }

    private static func parseWorktreeList(_ data: Data) -> [(path: String, branch: String?)] {
        var items: [(path: String, branch: String?)] = []
        var path: String?
        var branch: String?
        var usable = true
        // Each attribute ends with NUL, and each record ends with one more NUL.
        for field in data.split(separator: 0, omittingEmptySubsequences: false) {
            let line = String(decoding: field, as: UTF8.self)
            if line.isEmpty {
                if let path, usable { items.append((path, branch)) }
                (path, branch, usable) = (nil, nil, true)
            } else if line.hasPrefix("worktree ") {
                path = String(line.dropFirst("worktree ".count))
            } else if line.hasPrefix("branch refs/heads/") {
                branch = String(line.dropFirst("branch refs/heads/".count))
            } else if line == "bare" || line.hasPrefix("prunable") {
                usable = false
            }
        }
        return items
    }

    /// A path-derived ID that survives restarts, so the phone can match earlier review records.
    private static func identifier(_ path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
