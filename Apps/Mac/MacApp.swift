import MMHost
import SwiftUI

@main
struct MacApp: App {
    @State private var model: MacModel

    init() {
        let model = MacModel()
        _model = State(initialValue: model)
        // The server runs until the app quits, even while no window is open.
        Task { await model.run() }
    }

    var body: some Scene {
        MenuBarExtra("mm", systemImage: model.problem == nil ? "eye" : "exclamationmark.triangle") {
            MenuContent(problem: model.problem)
        }
        Window("mm", id: "main") {
            MainView(model: model)
        }
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(needsSetup ? .presented : .suppressed)
    }

    private var needsSetup: Bool { model.projects?.folders.isEmpty ?? true }
}

private struct MenuContent: View {
    let problem: MacModel.Problem?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(problem?.message ?? "執行中")
        Button("開啟 mm…") {
            openWindow(id: "main")
            // Menu bar apps are not brought to the front by themselves.
            NSApp.activate()
        }
        Divider()
        Button("結束") { NSApp.terminate(nil) }
    }
}
