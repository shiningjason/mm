import MMCore

/// Why a Mac gave no usable answer, by what the user can do about it.
public enum ClientError: Error, Equatable {
    /// The Mac is asleep, offline or not on the tailnet.
    case offline
    /// The Mac no longer accepts this phone.
    case unpaired
    /// The phone cannot read its own token, for example while it is locked.
    case tokenUnreadable
    /// The Mac app is too old for this phone.
    case macOutdated
    /// This app is too old for the Mac.
    case phoneOutdated
    case server(ErrorResponse.Code)
    case invalidResponse
}
