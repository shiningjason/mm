import MMClient
import SwiftUI

/// The current source of one file.
struct SourceView: View {
    @State private var model: SourceModel

    init(phone: PhoneModel, itemID: String, path: String) {
        _model = State(initialValue: SourceModel(phone: phone, itemID: itemID, path: path))
    }

    var body: some View {
        LoadingView(state: model.state, refresh: model.refresh) { source in
            if let message = source.kind.message {
                ContentUnavailableView(message, systemImage: "doc")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(source.lines.indices, id: \.self) { index in
                            CodeLineView(number: index + 1, marker: nil, tokens: source.lines[index])
                        }
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded() }
    }
}
