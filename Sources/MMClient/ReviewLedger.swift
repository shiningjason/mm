import Foundation
import MMCore

public enum ReviewState: Sendable, Equatable {
    case unreviewed
    case reviewed
    /// Was reviewed, but the file changed afterwards.
    case changedSinceReview
}

/// Remembers which version of each file was reviewed. Holds no source code.
struct ReviewLedger: Codable, Sendable, Equatable {
    struct Record: Codable, Equatable {
        var fingerprint: String
        /// Stays true until the file is reviewed again, even if its content changes back.
        var isStale = false
    }

    private var worktrees: [String: [String: Record]] = [:]

    func state(of file: FileChange, in worktree: String) -> ReviewState {
        guard let record = worktrees[worktree]?[file.path] else { return .unreviewed }
        return !record.isStale && record.fingerprint == file.fingerprint ? .reviewed : .changedSinceReview
    }

    /// Marks exactly the versions passed in, which must be the ones on screen.
    mutating func setReviewed(_ isReviewed: Bool, _ files: [FileChange], in worktree: String) {
        for file in files {
            worktrees[worktree, default: [:]][file.path] =
                isReviewed ? Record(fingerprint: file.fingerprint) : nil
        }
    }

    /// Applies a complete, successfully loaded list of changes.
    mutating func update(with files: [FileChange], in worktree: String) {
        guard let records = worktrees[worktree] else { return }
        var updated: [String: Record] = [:]
        for file in files {
            guard var record = records[file.path] else { continue }
            if record.fingerprint != file.fingerprint { record.isStale = true }
            updated[file.path] = record
        }
        worktrees[worktree] = updated.isEmpty ? nil : updated
    }

    mutating func removeAll(ofMac macID: String) {
        worktrees = worktrees.filter { !$0.key.hasPrefix(WorktreeItem.idPrefix(ofMac: macID)) }
    }
}
