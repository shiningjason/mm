import Foundation

/// Where the phone keeps its state. Tests use memory instead of the keychain.
public protocol PhoneStorage: Sendable {
    func loadState() throws -> Data?
    func saveState(_ data: Data) throws
    /// Nil if the phone has no token for this Mac.
    func token(forMac id: String) throws -> String?
    func setToken(_ token: String?, forMac id: String) throws
}
