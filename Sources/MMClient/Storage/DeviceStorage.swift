import Foundation
import Security

/// Keeps the state in a file and the tokens in the keychain.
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

    public func token(forMac id: String) throws -> String? {
        var result: CFTypeRef?
        let query = query(id).merging([kSecReturnData: true]) { $1 }
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Self.error(status) }
        return String(decoding: data, as: UTF8.self)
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
