/// A changed file with its content.
public struct FileDiff: Codable, Sendable, Equatable {
    public var change: FileChange
    public var hunks: [DiffHunk]

    public init(change: FileChange, hunks: [DiffHunk]) {
        self.change = change
        self.hunks = hunks
    }
}
