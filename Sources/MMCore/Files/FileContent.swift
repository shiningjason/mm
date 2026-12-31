/// The current source of one file.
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
