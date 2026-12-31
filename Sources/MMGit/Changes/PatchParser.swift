import Foundation
import MMCore

/// Reads the output of `git diff --full-index -p`.
struct PatchParser {
    /// The part of the output that belongs to one file.
    struct Section: Equatable {
        var isBinary = false
        /// The `<old>..<new>` part of `index <old>..<new>`, without the file mode.
        var blobs = ""
        var hunks: [DiffHunk] = []
        /// Raw bytes of the hunks without their `@@` headers, used for fingerprints.
        var rawBody = Data()

        var additions: Int { count(.added) }
        var deletions: Int { count(.removed) }

        private func count(_ kind: DiffLine.Kind) -> Int {
            hunks.reduce(0) { $0 + $1.lines.count { $0.kind == kind } }
        }
    }

    private static let newline: UInt8 = 0x0A
    private static let sectionPrefix = Array("diff --git ".utf8)
    private static let hunkPrefix = Array("@@ ".utf8)
    private static let binaryPrefix = Array("Binary files ".utf8)
    private static let indexPrefix = Array("index ".utf8)

    private var sections: [Section] = []
    private var oldLine = 0
    private var newLine = 0

    /// Splits lines by byte. Swift treats CRLF as one character, so splitting a String would miss it.
    static func parse(_ patch: Data) -> [Section] {
        var lines = patch.split(separator: newline, omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }
        var parser = PatchParser()
        for line in lines { parser.read(line) }
        return parser.sections
    }

    private mutating func read(_ line: Data) {
        // Every line in a hunk has a prefix character, so a leading `diff --git` always starts a section.
        if line.starts(with: Self.sectionPrefix) {
            sections.append(Section())
            return
        }
        guard let current = sections.indices.last else { return }
        if line.starts(with: Self.hunkPrefix) {
            startHunk(line, in: current)
        } else if sections[current].hunks.isEmpty {
            readHeader(line, in: current)
        } else {
            readContent(line, in: current)
        }
    }

    /// `@@ -12,3 +14,5 @@` starts at old line 12 and new line 14.
    private mutating func startHunk(_ line: Data, in section: Int) {
        let header = String(decoding: line, as: UTF8.self)
        let fields = header.split(separator: " ")
        guard fields.count >= 3,
            let old = fields[1].dropFirst().split(separator: ",").first.flatMap({ Int($0) }),
            let new = fields[2].dropFirst().split(separator: ",").first.flatMap({ Int($0) })
        else { return }
        (oldLine, newLine) = (old, new)
        sections[section].hunks.append(DiffHunk(header: header, lines: []))
        sections[section].rawBody.append(contentsOf: Self.hunkPrefix)
        sections[section].rawBody.append(Self.newline)
    }

    private mutating func readHeader(_ line: Data, in section: Int) {
        if line.starts(with: Self.binaryPrefix) {
            sections[section].isBinary = true
        } else if line.starts(with: Self.indexPrefix) {
            let fields = String(decoding: line, as: UTF8.self).split(separator: " ")
            if fields.count > 1 { sections[section].blobs = String(fields[1]) }
        }
    }

    private mutating func readContent(_ line: Data, in section: Int) {
        guard let marker = line.first else { return }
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
            return
        }
        let hunk = sections[section].hunks.count - 1
        sections[section].hunks[hunk].lines.append(parsed)
        sections[section].rawBody.append(contentsOf: line)
        sections[section].rawBody.append(Self.newline)
    }
}
