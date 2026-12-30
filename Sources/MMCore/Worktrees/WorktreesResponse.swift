/// All open worktrees of a Mac.
public struct WorktreesResponse: Codable, Sendable, Equatable {
    public var worktrees: [WorktreeSummary]

    public init(worktrees: [WorktreeSummary]) {
        self.worktrees = worktrees
    }
}
