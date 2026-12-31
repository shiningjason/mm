import Foundation

/// Reads the NUL-separated output of `git diff --raw` and `--patch-with-raw`.
enum RawDiffParser {
    struct File {
        let entry: RawDiffEntry
        let sections: [PatchParser.Section]
    }

    /// Reads output that contains only raw records.
    static func entries(in output: Data) throws -> [RawDiffEntry] {
        var rest = output[...]
        return try readEntries(from: &rest)
    }

    /// `--patch-with-raw -z` prints raw records, then one more NUL, then the patch.
    /// Both use the same order, so files are matched by position instead of parsing patch paths.
    static func files(in output: Data) throws -> [File] {
        var rest = output[...]
        let entries = try readEntries(from: &rest)
        if rest.first == 0 { rest = rest.dropFirst() }

        var sections = PatchParser.parse(Data(rest))[...]
        var files: [File] = []
        for entry in entries {
            // For a type change, git prints two sections: a deletion and an addition.
            let count = entry.status == "T" ? 2 : 1
            guard sections.count >= count else {
                throw CommandError.unexpectedOutput("diff: fewer patch sections than files")
            }
            files.append(File(entry: entry, sections: Array(sections.prefix(count))))
            sections = sections.dropFirst(count)
        }
        guard sections.isEmpty else {
            throw CommandError.unexpectedOutput("diff: more patch sections than files")
        }
        return files
    }

    /// Leaves whatever follows the records in `rest`.
    private static func readEntries(from rest: inout Data) throws -> [RawDiffEntry] {
        var entries: [RawDiffEntry] = []
        while rest.first == UInt8(ascii: ":") {
            let fields = try readField(from: &rest).dropFirst().split(separator: " ")
            guard fields.count == 5, let status = fields[4].first else {
                throw CommandError.unexpectedOutput("raw diff: wrong number of fields")
            }
            let first = try readField(from: &rest)
            let second = status == "R" ? try readField(from: &rest) : nil
            entries.append(
                RawDiffEntry(
                    oldMode: String(fields[0]), newMode: String(fields[1]), status: status,
                    oldPath: second == nil ? nil : first, path: second ?? first))
        }
        return entries
    }

    private static func readField(from rest: inout Data) throws -> String {
        guard let end = rest.firstIndex(of: 0) else {
            throw CommandError.unexpectedOutput("raw diff: missing NUL")
        }
        defer { rest = rest[rest.index(after: end)...] }
        return String(decoding: rest[..<end], as: UTF8.self)
    }
}
