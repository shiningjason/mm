import SwiftUI

@main
struct MacApp: App {
    @State private var model = MacModel()

    var body: some Scene {
        MenuBarExtra("mm", systemImage: model.problem == nil ? "eye" : "exclamationmark.triangle") {
            MenuContent(model: model)
        }
        Window("mm", id: "main") {
            MainView(model: model)
        }
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(model.configuration.roots.isEmpty ? .presented : .suppressed)
    }
}

private struct MenuContent: View {
    let model: MacModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.problem ?? "執行中")
        Button("開啟 mm…") {
            openWindow(id: "main")
            // Menu bar apps are not brought to the front by themselves.
            NSApp.activate()
        }
        Divider()
        Button("結束") { NSApp.terminate(nil) }
    }
}
