import CryptoKit
import Foundation

/// Values that must survive restarts. Losing them resets the review progress on every phone.
public struct MacIdentity: Codable, Sendable, Equatable {
    public let id: String
    let fingerprintSecret: Data

    public var fingerprintKey: SymmetricKey { SymmetricKey(data: fingerprintSecret) }

    /// Loads the identity from the state directory, creating it on first use.
    public static func load(from directory: URL) throws -> MacIdentity {
        let file = JSONFile<MacIdentity>(url: directory.appending(path: "identity.json"))
        if let identity = try file.load() { return identity }
        let identity = MacIdentity(
            id: UUID().uuidString,
            fingerprintSecret: SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
        try file.save(identity)
        return identity
    }
}
