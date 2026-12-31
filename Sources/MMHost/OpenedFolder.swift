import Foundation

/// A folder the user has opened to paired phones.
public struct OpenedFolder: Identifiable, Sendable, Equatable {
    public let url: URL
    /// False if the folder is missing or macOS does not let the app read it.
    public let isReadable: Bool

    public var id: URL { url }
}
