/// What a worktree is compared with.
public struct DiffBase: Sendable, Equatable {
    /// Branch name for display, such as origin/main. Nil when the base is HEAD or an empty tree.
    public let name: String?
    /// A commit or tree that can be passed to `git diff`.
    public let object: String
}
