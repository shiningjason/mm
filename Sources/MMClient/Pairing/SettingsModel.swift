import Observation

/// The state of one visit to the settings screen.
@MainActor @Observable
public final class SettingsModel {
    /// The system's reason why the last Mac could not be removed.
    public private(set) var removeError: String?

    private let phone: PhoneModel

    public init(phone: PhoneModel) {
        self.phone = phone
    }

    public func remove(_ mac: PairedMac) {
        do { try phone.remove(mac) } catch { removeError = error.localizedDescription }
    }

    public func dismissRemoveError() { removeError = nil }
}
