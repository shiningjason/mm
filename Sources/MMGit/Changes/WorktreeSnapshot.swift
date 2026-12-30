import Foundation
import MMCore

/// All changes of a worktree at one moment.
public struct WorktreeSnapshot: Sendable, Equatable {
    public let base: DiffBase
    public let files: [FileDiff]
    /// The later of the last commit time and the newest modification time among changed files.
    public let lastChanged: Date?
}
