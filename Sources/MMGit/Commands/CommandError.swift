/// Why a command gave no usable result.
public enum CommandError: Error, Equatable {
    case launchFailed(String)
    case failed(status: Int32, message: String)
    case timedOut
    case outputTooLarge
    case unexpectedOutput(String)
}
