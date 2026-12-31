/// A block of nearby changes with the lines around them.
public struct DiffHunk: Codable, Sendable, Equatable {
    public var header: String
    public var lines: [DiffLine]

    public init(header: String, lines: [DiffLine]) {
        self.header = header
        self.lines = lines
    }
}
