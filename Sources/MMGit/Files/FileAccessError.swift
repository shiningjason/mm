/// Why a file or directory is not served.
public enum FileAccessError: Error, Equatable {
    /// Missing, forbidden and out-of-scope paths all return this, so callers cannot tell them apart.
    case notFound
}
