import LocalAuthentication
import Observation
import SwiftUI

/// Hides source code until the user is recognized. Off by default.
@MainActor @Observable
final class AppLock {
    private static let settingKey = "requiresFaceID"

    private(set) var isEnabled = UserDefaults.standard.bool(forKey: settingKey)
    private(set) var isLocked = UserDefaults.standard.bool(forKey: settingKey)
    /// Asks once per lock, so that cancelling does not bring the prompt straight back.
    private var shouldAsk = true

    func lock() {
        isLocked = isEnabled
        shouldAsk = true
    }

    func askIfNeeded() async {
        guard isLocked, shouldAsk else { return }
        await unlock()
    }

    func unlock() async {
        shouldAsk = false
        if await authenticate() { isLocked = false }
    }

    /// Asks first in both directions. Without a passcode, turning the lock on would lock the user out.
    func setEnabled(to isEnabled: Bool) async {
        guard await authenticate() else { return }
        self.isEnabled = isEnabled
        UserDefaults.standard.set(isEnabled, forKey: Self.settingKey)
    }

    /// Whether to show an alert or dialog about the item. They appear above the cover, so they wait until unlocked.
    func isPresenting<Item>(_ item: Item?, dismiss: @escaping () -> Void) -> Binding<Bool> {
        Binding(get: { item != nil && !self.isLocked }, set: { _ in dismiss() })
    }

    private func authenticate() async -> Bool {
        // Cancelled and failed both mean that the app stays locked.
        let reason = "確認身分以查看程式碼"
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
