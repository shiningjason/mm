import Foundation

public struct SyntaxToken: Sendable, Equatable {
    public enum Kind: Sendable {
        case plain, keyword, string, number, comment
    }

    public let text: String
    public let kind: Kind
}

/// A small highlighter that covers common languages with one tokenizer.
public struct SyntaxHighlighter: Sendable {
    private struct Language {
        var keywords: Set<String>
        var lineComments: [String] = ["//"]
        var hasBlockComments = true
    }

    /// Longer lines, such as minified code, are shown without colors.
    private static let maxLineLength = 1000

    private let language: Language?
    private var isInBlockComment = false

    public init(path: String) {
        language = Self.language(for: path)
    }

    /// Call in order for each line of a file, so that block comments carry over.
    public mutating func tokens(in line: String) -> [SyntaxToken] {
        guard let language, line.utf8.count <= Self.maxLineLength else {
            return [SyntaxToken(text: line, kind: .plain)]
        }
        var tokens: [SyntaxToken] = []
        var plain = ""
        var rest = line[...]

        func add(_ text: Substring, _ kind: SyntaxToken.Kind) {
            if !plain.isEmpty { tokens.append(SyntaxToken(text: plain, kind: .plain)) }
            plain = ""
            if !text.isEmpty { tokens.append(SyntaxToken(text: String(text), kind: kind)) }
        }

        while let character = rest.first {
            let end: Substring.Index
            let kind: SyntaxToken.Kind
            if isInBlockComment || (language.hasBlockComments && rest.hasPrefix("/*")) {
                let start = isInBlockComment ? rest.startIndex : rest.index(rest.startIndex, offsetBy: 2)
                let close = rest[start...].range(of: "*/")
                isInBlockComment = close == nil
                (end, kind) = (close?.upperBound ?? rest.endIndex, .comment)
            } else if language.lineComments.contains(where: rest.hasPrefix) {
                (end, kind) = (rest.endIndex, .comment)
            } else if "\"'`".contains(character) {
                (end, kind) = (Self.endOfString(rest, quote: character), .string)
            } else if character.isLetter || character == "_" || character == "@" {
                end = rest.dropFirst().firstIndex { !$0.isLetter && !$0.isNumber && $0 != "_" } ?? rest.endIndex
                kind = language.keywords.contains(String(rest[..<end])) ? .keyword : .plain
            } else if character.isNumber {
                end = rest.firstIndex { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "_" } ?? rest.endIndex
                kind = .number
            } else {
                (end, kind) = (rest.index(after: rest.startIndex), .plain)
            }
            if kind == .plain { plain += rest[..<end] } else { add(rest[..<end], kind) }
            rest = rest[end...]
        }
        add("", .plain)
        return tokens
    }

    /// An unclosed quote counts as one plain character, since it is often an apostrophe.
    private static func endOfString(_ text: Substring, quote: Character) -> Substring.Index {
        var index = text.index(after: text.startIndex)
        while index < text.endIndex {
            if text[index] == quote { return text.index(after: index) }
            if text[index] == "\\" { index = text.index(after: index) }
            if index < text.endIndex { index = text.index(after: index) }
        }
        return text.index(after: text.startIndex)
    }

    private static func language(for path: String) -> Language? {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        let suffix = name.split(separator: ".").last.map { $0.lowercased() } ?? ""
        switch suffix {
        case "swift": return Language(keywords: swift)
        case "js", "jsx", "ts", "tsx", "mjs", "cjs", "vue", "svelte": return Language(keywords: script)
        case "c", "h", "cc", "cpp", "hpp", "m", "mm", "java", "kt", "cs", "go", "rs", "dart", "scala":
            return Language(keywords: systems)
        case "py", "rb", "sh", "bash", "zsh", "yml", "yaml", "toml", "makefile", "dockerfile":
            return Language(keywords: scripting, lineComments: ["#"], hasBlockComments: false)
        case "sql", "lua": return Language(keywords: sql, lineComments: ["--"])
        case "css", "scss", "less", "json", "php": return Language(keywords: ["true", "false", "null"])
        default: return nil
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.split(separator: " ").map(String.init))
    }

    private static let common = "if else for while do switch case default break continue return true false "
    private static let swift = words(
        common + "actor any as associatedtype async await catch class defer deinit enum extension fileprivate final "
            + "func guard import in init inout internal is let mutating nil open private protocol public repeat "
            + "self Self some static struct subscript super throw throws try typealias var where @MainActor @State")
    private static let script = words(
        common + "async await catch class const debugger delete export extends finally from function get implements "
            + "import in instanceof interface let new null of private public readonly set static super this throw try "
            + "type typeof undefined var void yield enum as")
    private static let systems = words(
        common + "abstract auto bool boolean chan char class const crate defer double enum extends extern final float "
            + "fn fun func go goto impl implements import int interface let long loop map match mod mut namespace new "
            + "nil null nullptr override package private protected pub public range select self short signed sizeof "
            + "static string struct super template this throw trait try type typedef union unsafe unsigned use using "
            + "val var virtual void when where")
    private static let scripting = words(
        common + "and as assert async await begin class def del done echo elif end esac except export False fi finally "
            + "from function global import in is lambda local module nil None not or pass raise require rescue self "
            + "then True try unless until with yield null")
    private static let sql = words(
        "SELECT FROM WHERE JOIN LEFT RIGHT INNER OUTER ON AS AND OR NOT NULL INSERT INTO VALUES UPDATE SET DELETE "
            + "CREATE TABLE ALTER DROP INDEX PRIMARY KEY GROUP BY ORDER LIMIT select from where join left right inner "
            + "outer on as and or not null insert into values update set delete create table alter drop index primary "
            + "key group by order limit function local end then if else return true false nil")
}
