import MMCore

/// A worktree as listed on the phone, along with what was last loaded.
public struct WorktreeItem: Identifiable, Sendable, Equatable {
    public let mac: PairedMac
    public let summary: WorktreeSummary
    /// Nil until first loaded. A failed refresh keeps the earlier value and sets `error`.
    public var changes: ChangesResponse?
    public var error: ClientError?

    public var additions: Int { changes?.files.reduce(0) { $0 + $1.additions } ?? 0 }
    public var deletions: Int { changes?.files.reduce(0) { $0 + $1.deletions } ?? 0 }
    public var id: String { Self.idPrefix(ofMac: mac.id) + summary.id }

    /// Review progress is saved under these IDs, so changing them loses it.
    static func idPrefix(ofMac macID: String) -> String { macID + "/" }
}
