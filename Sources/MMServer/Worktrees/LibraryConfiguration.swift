import Foundation

/// Which directories and repos the user has opened.
public struct LibraryConfiguration: Codable, Sendable, Equatable {
    public var roots: [URL]
    public var excludedRepoIDs: Set<String>
    /// Main branch overrides, keyed by repo ID.
    public var mainBranches: [String: String]

    public init(
        roots: [URL] = [], excludedRepoIDs: Set<String> = [], mainBranches: [String: String] = [:]
    ) {
        self.roots = roots
        self.excludedRepoIDs = excludedRepoIDs
        self.mainBranches = mainBranches
    }

    public static func load(from directory: URL) throws -> LibraryConfiguration {
        try file(in: directory).load() ?? LibraryConfiguration()
    }

    public func save(to directory: URL) throws {
        try Self.file(in: directory).save(self)
    }

    private static func file(in directory: URL) -> JSONFile<LibraryConfiguration> {
        JSONFile(url: directory.appending(path: "library.json"))
    }
}
