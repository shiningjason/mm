import Foundation

/// A paired phone.
public struct Device: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let pairedAt: Date
    let tokenHash: String
}
