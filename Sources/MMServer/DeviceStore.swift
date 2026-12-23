import Foundation

public struct Device: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let pairedAt: Date
    let tokenHash: String
}

/// Paired phones. Stores only hashes, so a leaked file does not reveal any token.
public actor DeviceStore {
    private let file: JSONFile<[Device]>
    public private(set) var devices: [Device]
    /// The current list, then every change to it. Supports one reader.
    public nonisolated let updates: AsyncStream<[Device]>
    private let continuation: AsyncStream<[Device]>.Continuation

    public init(directory: URL) throws {
        file = JSONFile(url: directory.appending(path: "devices.json"))
        devices = try file.load() ?? []
        (updates, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.yield(devices)
    }

    /// Adds a device and returns its token, which cannot be read again later.
    func add(name: String) throws -> String {
        let token = SecureToken.make(bitCount: 256)
        let device = Device(
            id: UUID().uuidString, name: name, pairedAt: Date(), tokenHash: SecureToken.hash(token))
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
