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
    func setEnabled(_ isEnabled: Bool) async {
        guard await authenticate() else { return }
        self.isEnabled = isEnabled
        UserDefaults.standard.set(isEnabled, forKey: Self.settingKey)
    }

    private func authenticate() async -> Bool {
        let reason = "確認身分以查看程式碼"
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

extension View {
    /// Covers the view while locked, and in the app switcher. Sheets need their own cover.
    func covered(by lock: AppLock) -> some View { modifier(Cover(lock: lock)) }
}

private struct Cover: ViewModifier {
    let lock: AppLock
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(lock.isLocked)
            .overlay {
                if lock.isLocked || phase != .active {
                    ZStack {
                        Rectangle().fill(.background).ignoresSafeArea()
                        if lock.isLocked {
                            Button("解鎖 mm", systemImage: "lock") { Task { await lock.unlock() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
    }
}
