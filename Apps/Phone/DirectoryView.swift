import MMClient
import MMCore
import SwiftUI

/// One directory of a worktree.
struct DirectoryView: View {
    let phone: PhoneModel
    let itemID: String
    @State private var model: DirectoryModel

    init(phone: PhoneModel, itemID: String, path: String) {
        self.phone = phone
        self.itemID = itemID
        _model = State(initialValue: DirectoryModel(phone: phone, itemID: itemID, path: path))
    }

    var body: some View {
        LoadingView(state: model.state, refresh: model.refresh) { entries in
            List(entries) { entry in
                NavigationLink {
                    EntryView(phone: phone, itemID: itemID, entry: entry)
                } label: {
                    Label(entry.name, systemImage: icon(for: entry.kind))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded() }
    }

    private func icon(for kind: TreeEntry.Kind) -> String {
        switch kind {
        case .directory: "folder"
        case .file: "doc.text"
        case .symlink: "arrow.up.right.square"
        }
    }
}

private struct EntryView: View {
    let phone: PhoneModel
    let itemID: String
    let entry: TreeEntry

    var body: some View {
        Group {
            if entry.kind == .directory {
                DirectoryView(phone: phone, itemID: itemID, path: entry.path)
            } else {
                SourceView(phone: phone, itemID: itemID, path: entry.path)
            }
        }
        .navigationTitle(entry.name)
    }
}
