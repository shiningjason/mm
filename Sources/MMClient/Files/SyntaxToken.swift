/// A piece of a source line that has one color.
public struct SyntaxToken: Sendable, Equatable {
    public enum Kind: Sendable {
        case plain, keyword, string, number, comment
    }

    public let text: String
    public let kind: Kind
}
