import Foundation

/// The changed files of a worktree, without their diffs.
public struct ChangesResponse: Codable, Sendable, Equatable {
    /// Nil when the changes are compared with HEAD or an empty tree.
    public var baseName: String?
    public var lastChanged: Date?
    public var files: [FileChange]

    public init(baseName: String?, lastChanged: Date?, files: [FileChange]) {
        self.baseName = baseName
        self.lastChanged = lastChanged
        self.files = files
    }
}
