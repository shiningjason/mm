import Foundation
import MMCore

/// A worktree and where it is on disk. The location never leaves the Mac.
public struct OpenWorktree: Sendable, Equatable {
    public let summary: WorktreeSummary
    public let url: URL
}
