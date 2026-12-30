import SwiftUI
import UIKit

extension View {
    /// Refreshes when the view first appears and each time the app comes back from the background.
    func refreshesOnOpen(_ refresh: @escaping @MainActor () async -> Void) -> some View {
        task { await refresh() }
            // Unlike the scene phase, this ignores Face ID prompts and Control Center.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                Task { await refresh() }
            }
    }
}
