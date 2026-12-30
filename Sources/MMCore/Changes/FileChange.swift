/// One changed file in a worktree.
public struct FileChange: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable {
        case added, modified, deleted, renamed
    }

    public var path: String
    public var oldPath: String?
    public var status: Status
    public var kind: ContentKind
    public var additions: Int
    public var deletions: Int
    public var fingerprint: String

    public var id: String { path }

    public init(
        path: String, oldPath: String?, status: Status, kind: ContentKind,
        additions: Int, deletions: Int, fingerprint: String
    ) {
        self.path = path
        self.oldPath = oldPath
        self.status = status
        self.kind = kind
        self.additions = additions
        self.deletions = deletions
        self.fingerprint = fingerprint
    }
}
