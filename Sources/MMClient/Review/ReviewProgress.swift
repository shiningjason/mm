/// How many of a worktree's changed files are reviewed.
public struct ReviewProgress: Sendable, Equatable {
    public let reviewed: Int
    public let total: Int
}
