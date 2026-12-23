import Foundation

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

public struct PairRequest: Codable, Sendable, Equatable {
    public var code: String
    public var deviceName: String

    public init(code: String, deviceName: String) {
        self.code = code
        self.deviceName = deviceName
    }
}

public struct PairResponse: Codable, Sendable, Equatable {
    public var token: String
    public var macID: String
    public var macName: String

    public init(token: String, macID: String, macName: String) {
        self.token = token
        self.macID = macID
        self.macName = macName
    }
}

public struct WorktreesResponse: Codable, Sendable, Equatable {
    public var worktrees: [WorktreeSummary]

    public init(worktrees: [WorktreeSummary]) {
        self.worktrees = worktrees
    }
}

public struct ChangesResponse: Codable, Sendable, Equatable {
    /// Nil when the changes are compared with HEAD or an empty tree.
    public var baseName: String?
    public var lastChanged: Date?
    public var files: [FileChange]

    public init(baseName: String?, lastChanged: Date?, files: [FileChange]) {
        self.baseName = baseName
        self.lastChanged = lastChanged
        self.files = files
    }
}

public struct ErrorResponse: Codable, Sendable, Equatable {
    public enum Code: String, Codable, Sendable {
        case badRequest, unauthorized, invalidPairingCode, forbidden, notFound
        case gitFailed, timedOut, tooLarge, internalError
    }

    public var code: Code

    public init(code: Code) {
        self.code = code
    }
}
