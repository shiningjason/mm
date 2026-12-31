import Foundation

/// A phone that can read this Mac.
public struct PairedDevice: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let pairedAt: Date
}
