import MMHost
import SwiftUI

/// The app's only window.
struct MainView: View {
    let model: MacModel

    var body: some View {
        TabView {
            Tab("連線", systemImage: "iphone.and.arrow.forward") { ConnectionView(model: model) }
            Tab("專案", systemImage: "folder") {
                if let projects = model.projects {
                    ProjectsView(model: projects)
                } else {
                    ContentUnavailableView(
                        model.problem?.message ?? "無法讀取設定", systemImage: "exclamationmark.triangle")
                }
            }
        }
        .frame(minWidth: 520, minHeight: 480)
        .task { await model.refresh() }
    }
}
