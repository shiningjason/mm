import Foundation

/// Decides which files hold secrets, so that only their names are shown.
enum SensitivePath {
    private static let names: Set<String> = [
        ".env", ".netrc", "id_rsa", "id_ed25519", "id_ecdsa", "id_dsa",
    ]
    private static let allowed: Set<String> = [".env.example", ".env.sample", ".env.template"]
    private static let suffixes = [".pem", ".key", ".p12", ".pfx"]

    /// Checks only the file name, ignoring case.
    static func matches(_ path: String) -> Bool {
        let name = (path.split(separator: "/").last.map(String.init) ?? path).lowercased()
        if allowed.contains(name) { return false }
        return names.contains(name)
            || name.hasPrefix(".env.")
            || suffixes.contains { name.hasSuffix($0) }
    }
}
