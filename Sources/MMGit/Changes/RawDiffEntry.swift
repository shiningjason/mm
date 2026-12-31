import CryptoKit
import Foundation
import MMCore

/// One file in the output of `git diff --raw`.
struct RawDiffEntry {
    enum Content {
        case sections([PatchParser.Section])
        /// The stamp changes whenever the file does.
        case unreadable(stamp: String)
    }

    let oldMode: String
    let newMode: String
    /// The letter git uses, such as `M` for modified.
    let status: Character
    let oldPath: String?
    let path: String

    /// The key makes the fingerprint useless for guessing the content.
    func fileDiff(_ content: Content, key: SymmetricKey) -> FileDiff {
        let kind = kind(of: content)
        let sections = if case .sections(let sections) = content { sections } else { [PatchParser.Section]() }
        return FileDiff(
            change: FileChange(
                path: path, oldPath: oldPath, status: changeStatus,
                kind: kind,
                additions: sections.reduce(0) { $0 + $1.additions },
                deletions: sections.reduce(0) { $0 + $1.deletions },
                fingerprint: fingerprint(of: content, key: key)),
            hunks: kind == .sensitive ? [] : sections.flatMap(\.hunks))
    }

    private func kind(of content: Content) -> ContentKind {
        guard case .sections(let sections) = content else { return .unreadable }
        if SensitivePath.matches(path) || oldPath.map(SensitivePath.matches) == true { return .sensitive }
        return sections.contains(where: \.isBinary) ? .binary : .text
    }

    private var changeStatus: FileChange.Status {
        switch status {
        case "A": .added
        case "D": .deleted
        case "R": .renamed
        default: .modified
        }
    }

    /// Changing how this is calculated resets the review progress on every phone.
    private func fingerprint(of content: Content, key: SymmetricKey) -> String {
        var hmac = HMAC<SHA256>(key: key)
        func add(_ data: Data) {
            withUnsafeBytes(of: UInt64(data.count).littleEndian) { hmac.update(data: $0) }
            hmac.update(data: data)
        }
        for field in [changeStatus.rawValue, oldPath ?? "", path, oldMode, newMode] {
            add(Data(field.utf8))
        }
        switch content {
        case .sections(let sections):
            for section in sections { add(section.isBinary ? Data(section.blobs.utf8) : section.rawBody) }
        case .unreadable(let stamp): add(Data(stamp.utf8))
        }
        return hmac.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
