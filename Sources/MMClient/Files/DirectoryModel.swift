import MMCore
import Observation

/// The state of the screen that lists one directory of a worktree.
@MainActor @Observable
public final class DirectoryModel {
    public private(set) var state = LoadState<[TreeEntry]>.loading

    private let phone: PhoneModel
    private let itemID: String
    private let path: String

    /// An empty path means the top level of the worktree.
    public init(phone: PhoneModel, itemID: String, path: String) {
        self.phone = phone
        self.itemID = itemID
        self.path = path
    }

    /// Call when the screen appears. Coming back to it does not load again.
    public func loadIfNeeded() async {
        if case .loading = state { await refresh() }
    }

    public func refresh() async {
        do {
            state = .loaded(try await phone.entries(in: path, of: itemID))
        } catch let error as ClientError {
            state = .failed(error)
        } catch {
            // Cancelled by leaving the screen. It loads when the user comes back.
        }
    }
}
