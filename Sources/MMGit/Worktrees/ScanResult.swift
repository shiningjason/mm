import Foundation

/// Everything one scan found, including what it could not read.
public struct ScanResult: Sendable, Equatable {
    public var worktrees: [OpenWorktree] = []
    /// Paths of projects that could not be read. They do not affect other projects.
    public var failures: [String] = []
    /// Opened directories that are missing or that macOS does not let the app read.
    public var unreadableRoots: [URL] = []
}
