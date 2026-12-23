import Foundation

/// One file's section in the output of `git diff --full-index -p`.
public struct PatchSection: Sendable, Equatable {
    public var isBinary = false
    /// The `<old>..<new>` part of `index <old>..<new>`, without the file mode.
    public var blobs = ""
    public var hunks: [DiffHunk] = []
    /// Raw bytes of the hunks without their `@@` headers, used for fingerprints.
    public var rawBody = Data()

    public init() {}

    public var additions: Int { count(.added) }
    public var deletions: Int { count(.removed) }

    private func count(_ kind: DiffLine.Kind) -> Int {
        hunks.reduce(0) { $0 + $1.lines.count { $0.kind == kind } }
    }
}

public enum PatchParser {
    /// Splits lines by byte. Swift treats CRLF as one character, so splitting a String would miss it.
    public static func parse(_ data: Data) -> [PatchSection] {
        var sections: [PatchSection] = []
        var oldLine = 0
        var newLine = 0

        var lines = data.split(separator: 0x0A, omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }

        for line in lines {
            // Every line in a hunk has a prefix character, so a leading `diff --git` always starts a section.
            if line.starts(with: Self.sectionPrefix) {
                sections.append(PatchSection())
                continue
            }
            guard let current = sections.indices.last else { continue }

            if line.starts(with: Self.hunkPrefix) {
                let header = String(decoding: line, as: UTF8.self)
                guard let start = hunkStart(header) else { continue }
                (oldLine, newLine) = start
                sections[current].hunks.append(DiffHunk(header: header, lines: []))
                sections[current].rawBody.append(contentsOf: Self.hunkPrefix)
                sections[current].rawBody.append(0x0A)
                continue
            }

            guard !sections[current].hunks.isEmpty else {
                if line.starts(with: Self.binaryPrefix) {
                    sections[current].isBinary = true
                } else if line.starts(with: Self.indexPrefix) {
                    let fields = String(decoding: line, as: UTF8.self).split(separator: " ")
                    if fields.count > 1 { sections[current].blobs = String(fields[1]) }
                }
                continue
            }

            guard let marker = line.first else { continue }
            let text = String(decoding: line.dropFirst(), as: UTF8.self)
            let parsed: DiffLine
            switch marker {
            case UInt8(ascii: "+"):
                parsed = DiffLine(kind: .added, text: text, oldNumber: nil, newNumber: newLine)
                newLine += 1
            case UInt8(ascii: "-"):
                parsed = DiffLine(kind: .removed, text: text, oldNumber: oldLine, newNumber: nil)
                oldLine += 1
            case UInt8(ascii: " "):
                parsed = DiffLine(kind: .context, text: text, oldNumber: oldLine, newNumber: newLine)
                oldLine += 1
                newLine += 1
            case UInt8(ascii: "\\"):
                parsed = DiffLine(kind: .noNewline, text: "", oldNumber: nil, newNumber: nil)
            default:
                continue
            }
            let hunk = sections[current].hunks.count - 1
            sections[current].hunks[hunk].lines.append(parsed)
            sections[current].rawBody.append(contentsOf: line)
            sections[current].rawBody.append(0x0A)
        }
        return sections
    }

    private static let sectionPrefix = Array("diff --git ".utf8)
    private static let hunkPrefix = Array("@@ ".utf8)
    private static let binaryPrefix = Array("Binary files ".utf8)
    private static let indexPrefix = Array("index ".utf8)

    /// `@@ -12,3 +14,5 @@` → (12, 14)
    private static func hunkStart(_ header: String) -> (Int, Int)? {
        let fields = header.split(separator: " ")
        guard fields.count >= 3,
            let old = fields[1].dropFirst().split(separator: ",").first.flatMap({ Int($0) }),
            let new = fields[2].dropFirst().split(separator: ",").first.flatMap({ Int($0) })
        else { return nil }
        return (old, new)
    }
}
