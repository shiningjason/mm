import MMClient
import SwiftUI

/// Shows a value once it is loaded, and lets the user pull to refresh or retry.
struct LoadingView<Value: Sendable, Content: View>: View {
    let state: LoadState<Value>
    let refresh: () async -> Void
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        switch state {
        case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let value): content(value).refreshable { await refresh() }
        case .failed(let error):
            ContentUnavailableView {
                Label(error.message, systemImage: "exclamationmark.triangle")
            } actions: {
                Button("重試") { Task { await refresh() } }
            }
        }
    }
}
