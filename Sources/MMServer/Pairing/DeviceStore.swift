import Foundation

/// Paired phones. Stores only hashes, so a leaked file does not reveal any token.
public actor DeviceStore {
    private static let maxNameLength = 64

    private let file: JSONFile<[Device]>
    public private(set) var devices: [Device]
    /// The current list, then every change to it. Supports one reader.
    public nonisolated let updates: AsyncStream<[Device]>
    private let continuation: AsyncStream<[Device]>.Continuation
    private let codes: PairingCodes
    private let now: @Sendable () -> Date

    public init(
        directory: URL, codes: PairingCodes, now: @escaping @Sendable () -> Date = { Date() }
    ) throws {
        self.codes = codes
        self.now = now
        file = JSONFile(url: directory.appending(path: "devices.json"))
        devices = try file.load() ?? []
        (updates, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.yield(devices)
    }

    /// Uses up the code and returns the new device's token, which cannot be read again later.
    func pair(name: String, code: String) async throws -> String {
        let printable = name.filter { !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        let name = String(printable.prefix(Self.maxNameLength))
        guard !name.isEmpty else { throw PairingError.invalidName }
        guard await codes.redeem(code) else { throw PairingError.invalidCode }
        let token = SecureToken.make(bitCount: 256)
        let device = Device(
            id: UUID().uuidString, name: name, pairedAt: now(), tokenHash: SecureToken.hash(token))
        try replace(with: devices + [device])
        return token
    }

    public func revoke(id: String) throws {
        try replace(with: devices.filter { $0.id != id })
    }

    func isValid(token: String) -> Bool {
        let hash = SecureToken.hash(token)
        return devices.contains { $0.tokenHash == hash }
    }

    private func replace(with updated: [Device]) throws {
        try file.save(updated)
        devices = updated
        continuation.yield(updated)
    }
}
