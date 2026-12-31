import MMClient
import MMCore
import SwiftUI

/// One worktree: its changes, or all of its files.
struct WorktreeView: View {
    private enum Page {
        case changes, files
    }

    let phone: PhoneModel
    @State private var review: ReviewModel
    @State private var page = Page.changes

    init(phone: PhoneModel, itemID: String) {
        self.phone = phone
        _review = State(initialValue: ReviewModel(phone: phone, itemID: itemID))
    }

    var body: some View {
        Group {
            if let item = review.item {
                switch page {
                case .changes: ChangesView(review: review, progress: phone.progress(of: item))
                case .files: DirectoryView(phone: phone, itemID: item.id, path: "")
                }
            } else {
                ContentUnavailableView("這個 worktree 已不存在", systemImage: "folder.badge.questionmark")
            }
        }
        .navigationTitle(review.item?.summary.branch ?? review.item?.summary.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            Picker("檢視", selection: $page) {
                Text("變更").tag(Page.changes)
                Text("檔案").tag(Page.files)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .background(.bar)
        }
    }
}
