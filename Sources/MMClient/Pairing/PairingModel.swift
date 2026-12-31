import Foundation
import MMCore
import Observation

/// The steps from opening a pairing link to being paired.
@MainActor @Observable
public final class PairingModel {
    public enum Failure: Sendable, Equatable {
        case invalidLink
        case refused(ClientError)
        /// The keychain did not accept the token.
        case notSaved(reason: String)
    }

    /// Waits for the user to confirm the address, because any website can open a link.
    public private(set) var pendingLink: PairingLink?
    public private(set) var isPairing = false
    public private(set) var failure: Failure?

    private let phone: PhoneModel

    public init(phone: PhoneModel) {
        self.phone = phone
    }

    /// Takes a scanned, opened or pasted link. Nil means that there was no link at all.
    public func open(_ url: URL?) {
        pendingLink = url.flatMap { PairingLink(url: $0) }
        failure = pendingLink == nil ? .invalidLink : nil
    }

    public func pair(with link: PairingLink, deviceName: String) async {
        isPairing = true
        defer { isPairing = false }
        do {
            try await phone.pair(with: link, deviceName: deviceName)
        } catch let error as ClientError {
            failure = .refused(error)
        } catch {
            failure = .notSaved(reason: error.localizedDescription)
        }
    }

    public func dismissLink() { pendingLink = nil }

    public func dismissFailure() { failure = nil }
}
