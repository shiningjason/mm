/// Whether the content of a file can be shown, and if not, why.
public enum ContentKind: String, Codable, Sendable {
    case text, binary, sensitive, tooLarge
    /// The Mac user has no permission to read the file.
    case unreadable
}
