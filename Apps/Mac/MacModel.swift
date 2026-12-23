import Foundation
import Hummingbird
import MMCore
import MMGit
import MMServer
import Observation
import ServiceManagement

struct Project: Identifiable {
    let id: String
    let name: String
    let worktrees: [OpenWorktree]
}

struct ActivePairing: Equatable {
    let code: String
    let url: URL
    let expiresAt: Date
}

@MainActor @Observable
final class MacModel {
    static let port = 48710

    private(set) var configuration = LibraryConfiguration()
    private(set) var projects: [Project] = []
    private(set) var unreadableRoots: [URL] = []
    private(set) var failures: [String] = []
    private(set) var devices: [Device] = []
    private(set) var tailscale: TailscaleStatus?
    private(set) var pairing: ActivePairing?
    private(set) var isScanning = false
    /// Why the phone cannot connect, or nil if the server runs.
    private(set) var problem: String?
    /// The last action that failed.
    var actionError: String?

    private let state = URL.applicationSupportDirectory.appending(path: "mm")
    private let codes = PairingCodes()
    private var library: WorktreeLibrary?
    private var deviceStore: DeviceStore?

    init() {
        do {
            let identity = try MacIdentity.load(from: state)
            let deviceStore = try DeviceStore(directory: state)
            configuration = try LibraryConfiguration.load(from: state)
            let library = WorktreeLibrary(
                fingerprintKey: identity.fingerprintKey, configuration: configuration)
            let server = APIServer(
                identity: identity, macName: Host.current().localizedName ?? "Mac", devices: deviceStore,
                codes: codes, library: library)
            self.library = library
            self.deviceStore = deviceStore
            Task { await run(server) }
            Task { for await devices in deviceStore.updates { self.devices = devices } }
        } catch {
            problem = "無法讀取設定：\(error.localizedDescription)"
        }
    }

    private func run(_ server: APIServer) async {
        do {
            // The app handles quitting itself, so the server must not install signal handlers.
            try await server.makeApplication(port: Self.port).runService(gracefulShutdownSignals: [])
            problem = "伺服器已停止，請重新開啟 mm"
        } catch {
            problem = "無法啟動伺服器，連接埠 \(Self.port) 可能被占用"
        }
    }

    func refresh() async {
        async let status = TailscaleStatus.current(port: Self.port)
        await scan()
        tailscale = await status
    }

    // MARK: - Projects

    func scan() async {
        guard let library else { return }
        isScanning = true
        defer { isScanning = false }
        let result = await library.refresh()
        projects = Dictionary(grouping: result.worktrees, by: \.summary.repoID)
            .map { Project(id: $0.key, name: $0.value[0].summary.repoName, worktrees: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        unreadableRoots = result.unreadableRoots
        failures = result.failures
    }

    func addRoots(_ urls: [URL]) async {
        await change { $0.roots += urls.filter { !configuration.roots.contains($0) } }
        await scan()
    }

    func removeRoot(_ url: URL) async {
        await change { $0.roots.removeAll { $0 == url } }
        await scan()
    }

    func setOpen(_ isOpen: Bool, _ project: Project) async {
        await change {
            if isOpen {
                $0.excludedRepoIDs.remove(project.id)
            } else {
                $0.excludedRepoIDs.insert(project.id)
            }
        }
    }

    func setMainBranch(_ name: String, _ project: Project) async {
        let name = name.trimmingCharacters(in: .whitespaces)
        await change { $0.mainBranches[project.id] = name.isEmpty ? nil : name }
    }

    private func change(_ body: (inout LibraryConfiguration) -> Void) async {
        var updated = configuration
        body(&updated)
        do {
            try updated.save(to: state)
            configuration = updated
            await library?.update(updated)
        } catch {
            actionError = "無法儲存設定：\(error.localizedDescription)"
        }
    }

    // MARK: - Pairing

    func startPairing() async {
        guard case .ready(let server) = tailscale else { return }
        let code = await codes.issue()
        guard let url = PairingLink(server: server, code: code)?.url else {
            actionError = "Tailscale 位址不正確"
            return
        }
        pairing = ActivePairing(code: code, url: url, expiresAt: Date().addingTimeInterval(PairingCodes.lifetime))
    }

    /// Hides the QR code once its code no longer works.
    func watchPairing() async {
        while let pairing, await codes.isActive(pairing.code) {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
        pairing = nil
    }

    func revoke(_ device: Device) async {
        do {
            try await deviceStore?.revoke(id: device.id)
        } catch {
            actionError = "無法移除裝置：\(error.localizedDescription)"
        }
    }

    // MARK: - Login item

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
            } catch {
                actionError = "無法變更登入時開啟：\(error.localizedDescription)"
            }
        }
    }
}
