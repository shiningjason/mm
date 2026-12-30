/// How far the review of one file is.
public enum ReviewState: Sendable, Equatable {
    case unreviewed
    case reviewed
    /// Was reviewed, but the file changed afterwards.
    case changedSinceReview
}
