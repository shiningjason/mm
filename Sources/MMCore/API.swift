import Foundation

/// Settings that both ends of the API share.
public enum API {
    /// Increase when a change breaks older apps.
    public static let version = 1
    public static let versionHeader = "MM-API-Version"

    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}
