import Foundation
import Security

public struct PairedMac: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public var name: String
    public var server: URL
}

/// Everything the phone keeps, except tokens and source code.
struct SavedState: Codable, Equatable {
    var macs: [PairedMac] = []
    var ledger = ReviewLedger()
}

/// Where the phone keeps its state. Tests use memory instead of the keychain.
public protocol PhoneStorage: Sendable {
    func loadState() throws -> Data?
    func saveState(_ data: Data) throws
    func token(forMac id: String) -> String?
    func setToken(_ token: String?, forMac id: String) throws
}

public struct DeviceStorage: PhoneStorage {
    private let service = "mm.device-token"
    private var file: URL { URL.applicationSupportDirectory.appending(path: "state.json") }

    public init() {}

    public func loadState() throws -> Data? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        return try Data(contentsOf: file)
    }

    public func saveState(_ data: Data) throws {
        try FileManager.default.createDirectory(
            at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtection])
        #else
            try data.write(to: file, options: .atomic)
        #endif
    }

    private func query(_ id: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: id,
            kSecUseDataProtectionKeychain: true,
        ]
    }

    public func token(forMac id: String) -> String? {
        var result: CFTypeRef?
        let query = query(id).merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setToken(_ token: String?, forMac id: String) throws {
        let deleted = SecItemDelete(query(id) as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw Self.error(deleted) }
        guard let token else { return }
        // Never leaves this phone, not even in a backup.
        let item = query(id).merging([
            kSecValueData: Data(token.utf8),
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw Self.error(status) }
    }

    private static func error(_ status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
}
