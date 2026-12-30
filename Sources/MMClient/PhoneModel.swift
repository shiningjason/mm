import Foundation
import MMCore
import Observation

/// The phone's state: paired Macs, their worktrees and review progress.
@MainActor @Observable
public final class PhoneModel {
    public enum Connection: Sendable, Equatable {
        case loading
        case online
        case failed(ClientError)
    }

    public private(set) var macs: [PairedMac]
    public private(set) var connections: [String: Connection] = [:]
    private(set) var ledger: ReviewLedger
    /// Set when saving fails, since progress would otherwise be lost without notice.
    public private(set) var saveFailed = false

    private var itemsByMac: [String: [WorktreeItem]] = [:]
    /// The newest request sent, and the newest one whose data is shown, by Mac or worktree ID.
    @ObservationIgnored private var sentRequests: [String: Int] = [:]
    @ObservationIgnored private var shownRequests: [String: Int] = [:]
    @ObservationIgnored private let storage: any PhoneStorage
    @ObservationIgnored private let transport: APIClient.Transport

    public init(
        storage: any PhoneStorage = DeviceStorage(), transport: @escaping APIClient.Transport = APIClient.network
    ) throws {
        self.storage = storage
        self.transport = transport
        let state = try storage.loadState().map { try JSONDecoder().decode(SavedState.self, from: $0) } ?? SavedState()
        macs = state.macs
        ledger = state.ledger
    }

    /// Worktrees of all Macs, most recently changed first.
    public var items: [WorktreeItem] {
        itemsByMac.values.joined().sorted {
            ($0.changes?.lastChanged ?? .distantPast, $1.id) > ($1.changes?.lastChanged ?? .distantPast, $0.id)
        }
    }

    // MARK: - Macs

    func pair(with link: PairingLink, deviceName: String) async throws {
        let response = try await APIClient(server: link.server, token: nil, transport: transport)
            .pair(code: link.code, deviceName: deviceName)
        try storage.setToken(response.token, forMac: response.macID)
        let mac = PairedMac(id: response.macID, name: response.macName, server: link.server)
        // Pairing the same Mac again keeps its review progress.
        macs = macs.filter { $0.id != mac.id } + [mac]
        save()
        await refresh(mac)
    }

    func remove(_ mac: PairedMac) throws {
        try storage.setToken(nil, forMac: mac.id)
        macs.removeAll { $0.id == mac.id }
        itemsByMac[mac.id] = nil
        connections[mac.id] = nil
        ledger.removeAll(ofMac: mac.id)
        save()
    }

    private func client(for mac: PairedMac) throws -> APIClient {
        do {
            return APIClient(server: mac.server, token: try storage.token(forMac: mac.id), transport: transport)
        } catch {
            throw ClientError.tokenUnreadable
        }
    }

    // MARK: - Loading

    /// Loads every Mac on its own, so a sleeping one does not hold up the others.
    public func refresh() async {
        await withTaskGroup(of: Void.self) { group in
            for mac in macs { group.addTask { await self.refresh(mac) } }
        }
    }

    private func refresh(_ mac: PairedMac) async {
        // Keep an earlier result on screen while refreshing.
        if connections[mac.id] == nil { connections[mac.id] = .loading }
        // In its own task, so that it finishes even if the screen that asked for it closes.
        await Task { await load(mac) }.value
    }

    public func refresh(_ item: WorktreeItem) async {
        await Task { await load(item) }.value
    }

    private func load(_ mac: PairedMac) async {
        let request = nextRequest(for: mac.id)
        do {
            let response = try await client(for: mac).worktrees()
            guard macs.contains(where: { $0.id == mac.id }), markShown(request, for: mac.id) else { return }
            let old = Dictionary(uniqueKeysWithValues: (itemsByMac[mac.id] ?? []).map { ($0.id, $0) })
            let items = response.worktrees.map { summary in
                var item = WorktreeItem(mac: mac, summary: summary)
                item.changes = old[item.id]?.changes
                return item
            }
            itemsByMac[mac.id] = items
            if isNewest(request, for: mac.id) { connections[mac.id] = .online }
            await withTaskGroup(of: Void.self) { group in
                for item in items { group.addTask { await self.refresh(item) } }
            }
        } catch let error as ClientError {
            if isNewest(request, for: mac.id) { connections[mac.id] = .failed(error) }
        } catch {
            // Only cancellation, which this task does not get.
        }
    }

    private func load(_ item: WorktreeItem) async {
        let request = nextRequest(for: item.id)
        do {
            let changes = try await client(for: item.mac).changes(worktreeID: item.summary.id)
            guard markShown(request, for: item.id) else { return }
            if isNewest(request, for: item.id) { update(item) { $0.error = nil } }
            apply(changes, to: item)
        } catch let error as ClientError {
            guard isNewest(request, for: item.id) else { return }
            if error == .server(.notFound) {
                itemsByMac[item.mac.id]?.removeAll { $0.id == item.id }
            } else {
                update(item) { $0.error = error }
            }
        } catch {
            // Only cancellation, which this task does not get.
        }
    }

    private func nextRequest(for id: String) -> Int {
        let request = sentRequests[id, default: 0] + 1
        sentRequests[id] = request
        return request
    }

    /// Only the newest request decides whether an error is shown.
    private func isNewest(_ request: Int, for id: String) -> Bool { request == sentRequests[id] }

    /// Data is shown as soon as it arrives. Returns false if newer data is already on screen.
    private func markShown(_ request: Int, for id: String) -> Bool {
        guard request > shownRequests[id, default: 0] else { return false }
        shownRequests[id] = request
        return true
    }

    /// Loads one diff. If the file changed since the list was loaded, updates the list to match.
    func diff(of file: FileChange, in item: WorktreeItem) async throws -> FileDiff {
        let diff = try await client(for: item.mac).diff(worktreeID: item.summary.id, path: file.path)
        // Skip this if the list was refreshed in the meantime, because it is newer than the diff.
        if diff.change != file, var changes = self.item(item.id)?.changes,
            let index = changes.files.firstIndex(of: file)
        {
            changes.files[index] = diff.change
            apply(changes, to: item)
        }
        return diff
    }

    public func item(_ id: String) -> WorktreeItem? {
        itemsByMac.values.joined().first { $0.id == id }
    }

    /// Shows a complete list of changes and unchecks reviewed files that differ.
    private func apply(_ changes: ChangesResponse, to item: WorktreeItem) {
        update(item) { $0.changes = changes }
        var updated = ledger
        updated.update(with: changes.files, in: item.id)
        guard updated != ledger || saveFailed else { return }
        ledger = updated
        save()
    }

    private func update(_ item: WorktreeItem, _ change: (inout WorktreeItem) -> Void) {
        guard var items = itemsByMac[item.mac.id], let index = items.firstIndex(where: { $0.id == item.id })
        else { return }
        change(&items[index])
        itemsByMac[item.mac.id] = items
    }

    // MARK: - Files

    func entries(in directory: String, of itemID: String) async throws -> [TreeEntry] {
        guard let item = item(itemID) else { throw ClientError.server(.notFound) }
        return try await client(for: item.mac).tree(worktreeID: item.summary.id, path: directory)
    }

    func content(of path: String, in itemID: String) async throws -> FileContent {
        guard let item = item(itemID) else { throw ClientError.server(.notFound) }
        return try await client(for: item.mac).file(worktreeID: item.summary.id, path: path)
    }

    // MARK: - Review

    public func progress(of item: WorktreeItem) -> ReviewProgress {
        let files = item.changes?.files ?? []
        return ReviewProgress(
            reviewed: files.count { ledger.state(of: $0, in: item.id) == .reviewed }, total: files.count)
    }

    func setReviewed(_ files: [FileChange], to isReviewed: Bool, in item: WorktreeItem) {
        ledger.setReviewed(files, to: isReviewed, in: item.id)
        save()
    }

    private func save() {
        do {
            try storage.saveState(JSONEncoder().encode(SavedState(macs: macs, ledger: ledger)))
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}
