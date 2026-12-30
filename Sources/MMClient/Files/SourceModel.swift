import MMCore
import Observation

/// The state of the screen that shows the source of one file.
@MainActor @Observable
public final class SourceModel {
    public struct Source: Sendable {
        public let kind: ContentKind
        /// Empty unless the kind is text.
        public let lines: [[SyntaxToken]]
    }

    public private(set) var state = LoadState<Source>.loading

    private let phone: PhoneModel
    private let itemID: String
    private let path: String

    public init(phone: PhoneModel, itemID: String, path: String) {
        self.phone = phone
        self.itemID = itemID
        self.path = path
    }

    /// Call when the screen appears. Coming back to it does not load again.
    public func loadIfNeeded() async {
        if case .loading = state { await refresh() }
    }

    public func refresh() async {
        do {
            state = .loaded(await Self.highlight(try await phone.content(of: path, in: itemID)))
        } catch let error as ClientError {
            state = .failed(error)
        } catch {
            // Cancelled by leaving the screen. It loads when the user comes back.
        }
    }

    /// Runs off the main thread, because coloring a large file takes a while.
    nonisolated private static func highlight(_ file: FileContent) async -> Source {
        guard let text = file.text else { return Source(kind: file.kind, lines: []) }
        var highlighter = SyntaxHighlighter(path: file.path)
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return Source(kind: file.kind, lines: lines.map { highlighter.tokens(in: String($0)) })
    }
}
