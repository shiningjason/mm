import Foundation
import MMCore
import Observation

public struct WorktreeItem: Identifiable, Sendable, Equatable {
    public let mac: PairedMac
    public let summary: WorktreeSummary
    /// Nil until first loaded. A failed refresh keeps the earlier value and sets `error`.
    public var changes: ChangesResponse?
    public var error: ClientError?

    public var id: String { Self.idPrefix(ofMac: mac.id) + summary.id }

    /// Review progress is saved under these IDs, so changing them loses it.
    static func idPrefix(ofMac macID: String) -> String { macID + "/" }
}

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
    @ObservationIgnored private let storage: any PhoneStorage
    @ObservationIgnored private let transport: APIClient.Transport

    public init(
        storage: any PhoneStorage = DeviceStorage(), transport: @escaping APIClient.Transport = APIClient.network
    ) throws {
        self.storage = storage
        self.transport = transport
        let state = try storage.loadState().map { try JSONDecoder().decode(SavedState.self, from: $0) }
        macs = state?.macs ?? []
        ledger = state?.ledger ?? ReviewLedger()
    }

    /// Worktrees of all Macs, most recently changed first.
    public var items: [WorktreeItem] {
        itemsByMac.values.joined().sorted {
            ($0.changes?.lastChanged ?? .distantPast, $1.id) > ($1.changes?.lastChanged ?? .distantPast, $0.id)
        }
    }

    // MARK: - Macs

    public func pair(with link: PairingLink, deviceName: String) async throws {
        let response = try await APIClient(server: link.server, token: nil, transport: transport)
            .pair(code: link.code, deviceName: deviceName)
        try storage.setToken(response.token, forMac: response.macID)
        let mac = PairedMac(id: response.macID, name: response.macName, server: link.server)
        // Pairing the same Mac again keeps its review progress.
        macs = macs.filter { $0.id != mac.id } + [mac]
        save()
        await refresh(mac)
    }

    public func remove(_ mac: PairedMac) throws {
        try storage.setToken(nil, forMac: mac.id)
        macs.removeAll { $0.id == mac.id }
        itemsByMac[mac.id] = nil
        connections[mac.id] = nil
        ledger.removeAll(ofMac: mac.id)
        save()
    }

    public func client(for mac: PairedMac) -> APIClient {
        APIClient(server: mac.server, token: storage.token(forMac: mac.id), transport: transport)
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
        let client = client(for: mac)
        do {
            let response = try await client.worktrees()
            let old = Dictionary(uniqueKeysWithValues: (itemsByMac[mac.id] ?? []).map { ($0.id, $0) })
            let items = response.worktrees.map { summary in
                var item = WorktreeItem(mac: mac, summary: summary)
                item.changes = old[item.id]?.changes
                return item
            }
            guard macs.contains(where: { $0.id == mac.id }) else { return }
            itemsByMac[mac.id] = items
            connections[mac.id] = .online
            await withTaskGroup(of: Void.self) { group in
                for item in items { group.addTask { await self.refresh(item) } }
            }
        } catch let error as ClientError {
            connections[mac.id] = .failed(error)
        } catch {
            if connections[mac.id] == .loading { connections[mac.id] = nil }
        }
    }

    public func refresh(_ item: WorktreeItem) async {
        do {
            let changes = try await client(for: item.mac).changes(worktreeID: item.summary.id)
            update(item) { $0.error = nil }
            apply(changes, to: item)
        } catch ClientError.server(.notFound) {
            itemsByMac[item.mac.id]?.removeAll { $0.id == item.id }
        } catch let error as ClientError {
            update(item) { $0.error = error }
        } catch {
            // Cancelled, for example by leaving the screen.
        }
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

    // MARK: - Review

    public func progress(of item: WorktreeItem) -> (reviewed: Int, total: Int) {
        let files = item.changes?.files ?? []
        return (files.count { ledger.state(of: $0, in: item.id) == .reviewed }, files.count)
    }

    func setReviewed(_ isReviewed: Bool, _ files: [FileChange], in item: WorktreeItem) {
        ledger.setReviewed(isReviewed, files, in: item.id)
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
