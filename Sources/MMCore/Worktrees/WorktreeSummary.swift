/// What the phone lists for each worktree.
public struct WorktreeSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var repoID: String
    public var repoName: String
    public var name: String
    /// Nil when HEAD is detached.
    public var branch: String?

    public init(id: String, repoID: String, repoName: String, name: String, branch: String?) {
        self.id = id
        self.repoID = repoID
        self.repoName = repoName
        self.name = name
        self.branch = branch
    }
}
