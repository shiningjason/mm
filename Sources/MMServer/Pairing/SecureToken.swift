import CryptoKit
import Foundation

/// Makes and hashes the secrets that phones use.
enum SecureToken {
    /// A URL-safe random string from the system's cryptographic generator.
    static func make(bitCount: Int) -> String {
        SymmetricKey(size: SymmetricKeySize(bitCount: bitCount))
            .withUnsafeBytes { Data($0) }
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func hash(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
