import MMCore

/// One row of the changes screen. Every line is its own row, so that long diffs load lazily.
public struct ChangeRow: Identifiable, Sendable {
    public enum Content: Sendable {
        case directory(ChangeTree, depth: Int)
        case file(FileChange, depth: Int)
        /// The file has no lines to show, for the reason given by its kind.
        case hidden(ContentKind)
        case unchanged
        case loading(FileChange)
        case failed(FileChange, ClientError)
        case hunk(header: String)
        case line(DiffLine, [SyntaxToken])
    }

    public let id: String
    public let content: Content

    public var isFile: Bool {
        if case .file = content { true } else { false }
    }

    init(_ id: String, _ content: Content) {
        self.id = id
        self.content = content
    }

    /// Coloring a large diff takes a while, so call this off the main thread.
    static func rows(for diff: FileDiff) -> [ChangeRow] {
        let path = diff.change.path
        if diff.hunks.isEmpty { return [ChangeRow("n:\(path)", .unchanged)] }
        return diff.hunks.enumerated().flatMap { hunkIndex, hunk in
            let id = "h:\(path):\(hunkIndex)"
            var old = SyntaxHighlighter(path: diff.change.oldPath ?? path)
            var new = SyntaxHighlighter(path: path)
            return [ChangeRow(id, .hunk(header: hunk.header))]
                + hunk.lines.enumerated().map { index, line in
                    // Unchanged lines belong to both versions, so both must see them.
                    let oldTokens = line.oldNumber == nil ? [] : old.tokens(in: line.text)
                    let newTokens = line.newNumber == nil ? [] : new.tokens(in: line.text)
                    return ChangeRow("\(id):\(index)", .line(line, line.newNumber == nil ? oldTokens : newTokens))
                }
        }
    }
}
