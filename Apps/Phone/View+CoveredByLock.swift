import SwiftUI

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
