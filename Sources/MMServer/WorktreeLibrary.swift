import CryptoKit
import Foundation
import MMCore
import MMGit

public struct LibraryConfiguration: Codable, Sendable, Equatable {
    public var roots: [URL]
    public var excludedRepoIDs: Set<String>
    /// Main branch overrides, keyed by repo ID.
    public var mainBranches: [String: String]

    public init(
        roots: [URL] = [], excludedRepoIDs: Set<String> = [], mainBranches: [String: String] = [:]
    ) {
        self.roots = roots
        self.excludedRepoIDs = excludedRepoIDs
        self.mainBranches = mainBranches
    }

    public static func load(from directory: URL) throws -> LibraryConfiguration {
        try file(in: directory).load() ?? LibraryConfiguration()
    }

    public func save(to directory: URL) throws {
        try Self.file(in: directory).save(self)
    }

    private static func file(in directory: URL) -> JSONFile<LibraryConfiguration> {
        JSONFile(url: directory.appending(path: "library.json"))
    }
}

/// Decides which worktrees are open. All reading goes through here, so nothing else needs to check.
public actor WorktreeLibrary {
    private static let maxCachedSnapshots = 8
    /// Lets scrolling through many files reuse one diff. The fingerprint always matches the content.
    private static let cacheLifetime: TimeInterval = 30

    private struct Cached {
        let date: Date
        let snapshot: WorktreeSnapshot

        var isExpired: Bool { Date().timeIntervalSince(date) >= WorktreeLibrary.cacheLifetime }
    }

    private let scanner: RepoScanner
    private let reader: WorktreeReader
    private let files: WorktreeFiles

    private var configuration: LibraryConfiguration
    private var generation = 0
    private var scanCount = 0
    private var scanned: (number: Int, result: ScanResult)?
    private var cached: [String: Cached] = [:]
    private var running: [String: Task<WorktreeSnapshot, any Error>] = [:]

    public init(fingerprintKey: SymmetricKey, configuration: LibraryConfiguration) {
        let git = GitRunner()
        scanner = RepoScanner(git: git)
        reader = WorktreeReader(git: git, fingerprintKey: fingerprintKey)
        files = WorktreeFiles(git: git)
        self.configuration = configuration
    }

    /// Takes effect at once, so an excluded repo can no longer be read by its old ID.
    public func update(_ configuration: LibraryConfiguration) {
        self.configuration = configuration
        generation += 1
        scanned = nil
        cached = [:]
        running = [:]
    }

    /// Lists excluded repos too, so that the Mac app can offer to open them again.
    public func refresh() async -> ScanResult {
        while true {
            let started = generation
            scanCount += 1
            let number = scanCount
            let result = await scanner.scan(roots: configuration.roots)
            // Discard the result if the configuration changed while scanning.
            if started == generation {
                // A scan that started earlier can finish later, and must not hide what a newer one found.
                if number > scanned?.number ?? 0 { scanned = (number, result) }
                return result
            }
        }
    }

    func openWorktrees() async -> [WorktreeSummary] {
        await refresh().worktrees.filter(isOpen).map(\.summary)
    }

    func entries(in directory: String, id: String) async throws -> [TreeEntry] {
        try await files.entries(in: directory, of: worktree(id: id).url)
    }

    func content(of path: String, id: String) async throws -> FileContent {
        try await files.content(of: path, in: worktree(id: id).url)
    }

    /// Simultaneous requests share one git run.
    func snapshot(id: String, allowsCached: Bool) async throws -> WorktreeSnapshot {
        // A run that is already going may have missed the latest edits, so wait for it and start another.
        let outdated = allowsCached ? nil : running[id]
        _ = await outdated?.result
        let worktree = try await worktree(id: id)
        if allowsCached, let hit = cached[id], !hit.isExpired { return hit.snapshot }
        if let task = running[id], task != outdated { return try await task.value }

        let started = generation
        let startDate = Date()
        let mainBranch = configuration.mainBranches[worktree.summary.repoID]
        let task = Task { [reader] in
            try await reader.snapshot(of: worktree.url, mainBranch: mainBranch)
        }
        running[id] = task
        let result = await task.result
        if started == generation {
            if running[id] == task { running[id] = nil }
            if case .success(let snapshot) = result { cache(Cached(date: startDate, snapshot: snapshot), id: id) }
        }
        return try result.get()
    }

    private func isOpen(_ worktree: OpenWorktree) -> Bool {
        !configuration.excludedRepoIDs.contains(worktree.summary.repoID)
    }

    private func worktree(id: String) async throws -> OpenWorktree {
        let result = if let scanned { scanned.result } else { await refresh() }
        guard let worktree = result.worktrees.first(where: { $0.summary.id == id }), isOpen(worktree),
            FileManager.default.fileExists(atPath: worktree.url.path)
        else { throw FileAccessError.notFound }
        return worktree
    }

    private func cache(_ entry: Cached, id: String) {
        cached[id] = entry
        while cached.count > Self.maxCachedSnapshots,
            let oldest = cached.min(by: { $0.value.date < $1.value.date })
        {
            cached[oldest.key] = nil
        }
        // Snapshots can take many megabytes, so do not keep them until the next request.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.cacheLifetime))
            await self?.removeExpired()
        }
    }

    private func removeExpired() {
        cached = cached.filter { !$0.value.isExpired }
    }
}
