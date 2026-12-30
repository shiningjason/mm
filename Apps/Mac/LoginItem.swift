import Observation
import ServiceManagement

/// Whether macOS opens the app when the user logs in.
@MainActor @Observable
final class LoginItem {
    private(set) var isEnabled = false
    /// The system's reason why the last change failed.
    private(set) var error: String?

    func setEnabled(to isEnabled: Bool) {
        do {
            if isEnabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            self.error = error.localizedDescription
        }
        refresh()
    }

    /// Call when the setting appears. The user can also change it in System Settings.
    func refresh() { isEnabled = SMAppService.mainApp.status == .enabled }

    func dismissError() { error = nil }
}
