import MMClient
import MMCore
import SwiftUI

@main
struct PhoneApp: App {
    @State private var model = Result { try PhoneModel() }
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            switch model {
            case .success(let model): HomeView(model: model, lock: lock)
            case .failure:
                // Starting empty would overwrite the saved Macs and review progress.
                ContentUnavailableView(
                    "無法讀取資料", systemImage: "exclamationmark.triangle",
                    description: Text("請解鎖 iPhone 後重新開啟 mm。"))
            }
        }
        .onChange(of: phase, initial: true) {
            if phase == .background { lock.lock() }
            if phase == .active { Task { await lock.askIfNeeded() } }
        }
    }
}
