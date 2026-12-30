import Foundation

/// Holds at most one pairing code, which expires, works once and allows few wrong guesses.
public actor PairingCodes {
    public static let lifetime: TimeInterval = 120
    static let maxFailures = 5

    private struct Active {
        let hash: String
        let expiresAt: Date
        var failures = 0
    }

    private let now: @Sendable () -> Date
    private var active: Active?

    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// Creates a new code and invalidates the previous one.
    public func issue() -> String {
        let code = SecureToken.make(bitCount: 128)
        active = Active(hash: SecureToken.hash(code), expiresAt: now().addingTimeInterval(Self.lifetime))
        return code
    }

    /// False once the code is used, replaced, expired or guessed at too often.
    public func isActive(_ code: String) -> Bool {
        guard let active, now() < active.expiresAt else { return false }
        return SecureToken.hash(code) == active.hash
    }

    /// Returns true and uses up the code if it is valid.
    func redeem(_ code: String) -> Bool {
        if isActive(code) {
            active = nil
            return true
        }
        active?.failures += 1
        if let active, active.failures >= Self.maxFailures { self.active = nil }
        return false
    }
}
