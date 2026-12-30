import Foundation
import MMCore
import MMServer
import Observation

/// The Mac app's state: the server, Tailscale and the paired phones.
@MainActor @Observable
public final class MacModel {
    /// Why phones cannot connect.
    public enum Problem: Sendable, Equatable {
        case settingsUnreadable(reason: String)
        case serverFailed(port: Int)
        case serverStopped
    }

    /// Why the user's last action had no effect.
    public enum ActionError: Sendable, Equatable {
        case deviceNotRevoked(reason: String)
        case invalidAddress
    }

    /// How far Tailscale is set up.
    public enum Tailscale: Sendable, Equatable {
        case notInstalled
        case notRunning
        /// The user still has to run the command.
        case notServing(command: String)
        /// The server is open to the public internet.
        case publicFunnel
        case ready(URL)
    }

    /// A QR code that a phone can scan once.
    public struct Pairing: Sendable, Equatable {
        public let url: URL
        public let expiresAt: Date
        let code: String
    }

    private struct Services {
        let server: APIServer
        let devices: DeviceStore
    }

    public static let defaultPort = 48710

    /// Nil while the server runs.
    public private(set) var problem: Problem?
    public private(set) var actionError: ActionError?
    /// Nil until first checked.
    public private(set) var tailscale: Tailscale?
    public private(set) var devices: [PairedDevice] = []
    public private(set) var pairing: Pairing?
    /// Nil if the settings could not be read. Starting empty would overwrite them.
    public let projects: ProjectsModel?

    @ObservationIgnored private let port: Int
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let checkTailscale: @Sendable (Int) async -> TailscaleStatus
    @ObservationIgnored private let codes: PairingCodes
    @ObservationIgnored private let services: Services?

    public init(
        directory: URL = .applicationSupportDirectory.appending(path: "mm"), port: Int = defaultPort,
        now: @escaping @Sendable () -> Date = { Date() },
        checkTailscale: @escaping @Sendable (Int) async -> TailscaleStatus = TailscaleReader().status
    ) {
        self.port = port
        self.now = now
        self.checkTailscale = checkTailscale
        let codes = PairingCodes(now: now)
        self.codes = codes
        do {
            let identity = try MacIdentity.load(from: directory)
            let devices = try DeviceStore(directory: directory, codes: codes, now: now)
            let configuration = try LibraryConfiguration.load(from: directory)
            let library = WorktreeLibrary(
                fingerprintKey: identity.fingerprintKey, configuration: configuration, now: now)
            let server = APIServer(
                identity: identity, macName: Host.current().localizedName ?? "Mac",
                devices: devices, library: library)
            services = Services(server: server, devices: devices)
            projects = ProjectsModel(library: library, configuration: configuration, directory: directory)
        } catch {
            services = nil
            projects = nil
            problem = .settingsUnreadable(reason: error.localizedDescription)
        }
    }

    // MARK: - Server

    /// Serves phones for as long as the app runs. Call once.
    public func run() async {
        guard let services else { return }
        async let updates: Void = followDevices(in: services.devices)
        do {
            try await services.server.run(port: port)
            problem = .serverStopped
        } catch {
            problem = .serverFailed(port: port)
        }
        await updates
    }

    /// Checks Tailscale and looks for projects again.
    public func refresh() async {
        async let status = checkTailscale(port)
        await projects?.scan()
        tailscale =
            switch await status {
            case .notInstalled: .notInstalled
            case .notRunning: .notRunning
            case .notServing: .notServing(command: TailscaleStatus.serveCommand(port: port))
            case .publicFunnel: .publicFunnel
            case .ready(let url): .ready(url)
            }
    }

    public func dismissError() { actionError = nil }

    // MARK: - Pairing

    public var canPair: Bool {
        guard case .ready = tailscale else { return false }
        return problem == nil
    }

    public func startPairing() async {
        guard canPair, case .ready(let server) = tailscale else { return }
        let code = await codes.issue()
        guard let url = PairingLink(server: server, code: code)?.url else {
            actionError = .invalidAddress
            return
        }
        pairing = Pairing(url: url, expiresAt: now().addingTimeInterval(PairingCodes.lifetime), code: code)
    }

    /// Hides the QR code once its code no longer works. Runs until then or until cancelled.
    public func watchPairing() async {
        guard let watched = pairing else { return }
        while await codes.isActive(watched.code) {
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
        // A newer code may be on screen by now.
        if pairing == watched { pairing = nil }
    }

    // MARK: - Devices

    public func revoke(_ device: PairedDevice) async {
        do {
            try await services?.devices.revoke(id: device.id)
        } catch {
            actionError = .deviceNotRevoked(reason: error.localizedDescription)
        }
    }

    private func followDevices(in store: DeviceStore) async {
        for await devices in store.updates {
            self.devices = devices.map { PairedDevice(id: $0.id, name: $0.name, pairedAt: $0.pairedAt) }
        }
    }
}
