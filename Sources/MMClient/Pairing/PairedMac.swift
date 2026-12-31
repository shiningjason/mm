import Foundation

/// A Mac this phone can connect to.
public struct PairedMac: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let server: URL
}
