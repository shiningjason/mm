import Foundation

public enum ChangeStatus: String, Codable, Sendable {
    case added, modified, deleted, renamed
}

public enum ContentKind: String, Codable, Sendable {
    case text, binary, sensitive, tooLarge
    /// The Mac user has no permission to read the file.
    case unreadable
}

public struct FileChange: Codable, Sendable, Equatable, Identifiable {
    public var path: String
    public var oldPath: String?
    public var status: ChangeStatus
    public var kind: ContentKind
    public var additions: Int
    public var deletions: Int
    public var fingerprint: String

    public var id: String { path }

    public init(
        path: String, oldPath: String?, status: ChangeStatus, kind: ContentKind,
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

public struct DiffLine: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case context, added, removed, noNewline
    }

    public var kind: Kind
    public var text: String
    public var oldNumber: Int?
    public var newNumber: Int?

    public init(kind: Kind, text: String, oldNumber: Int?, newNumber: Int?) {
        self.kind = kind
        self.text = text
        self.oldNumber = oldNumber
        self.newNumber = newNumber
    }
}

public struct DiffHunk: Codable, Sendable, Equatable {
    public var header: String
    public var lines: [DiffLine]

    public init(header: String, lines: [DiffLine]) {
        self.header = header
        self.lines = lines
    }
}

public struct FileDiff: Codable, Sendable, Equatable {
    public var change: FileChange
    public var hunks: [DiffHunk]

    public init(change: FileChange, hunks: [DiffHunk]) {
        self.change = change
        self.hunks = hunks
    }
}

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

public struct FileContent: Codable, Sendable, Equatable {
    public var path: String
    public var kind: ContentKind
    /// Set only when kind is text.
    public var text: String?

    public init(path: String, kind: ContentKind, text: String?) {
        self.path = path
        self.kind = kind
        self.text = text
    }
}
