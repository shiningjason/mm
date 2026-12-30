/// One item in a directory of a worktree.
public struct TreeEntry: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case directory, file, symlink
    }

    public var name: String
    public var path: String
    public var kind: Kind

    public var id: String { path }

    public init(name: String, path: String, kind: Kind) {
        self.name = name
        self.path = path
        self.kind = kind
    }
}
