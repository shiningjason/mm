/// A git repo found in the opened folders, with its worktrees.
public struct Project: Identifiable, Sendable, Equatable {
    public struct Worktree: Identifiable, Sendable, Equatable {
        public let id: String
        /// Nil when HEAD is detached.
        public let branch: String?
        public let path: String
    }

    public let id: String
    public let name: String
    public let worktrees: [Worktree]
    /// Whether paired phones can read it.
    public let isOpen: Bool
    /// The branch the user chose to compare with, or nil to find it automatically.
    public let mainBranch: String?
}
