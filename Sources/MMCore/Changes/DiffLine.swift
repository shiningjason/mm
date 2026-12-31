/// One line of a diff.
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
