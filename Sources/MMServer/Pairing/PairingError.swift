/// Why a phone could not be paired.
enum PairingError: Error {
    case invalidName
    /// Wrong, used, replaced or expired.
    case invalidCode
}
