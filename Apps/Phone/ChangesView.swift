import MMClient
import SwiftUI

/// All changes of a worktree in one column.
struct ChangesView: View {
    /// Not observed, because rebuilding the rows on every scroll step would make scrolling stutter.
    private final class Position {
        var visibleRows: Set<String> = []
    }

    let review: ReviewModel
    let progress: ReviewProgress
    @State private var position = Position()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(review.rows) { ChangeRowView(row: $0, review: review) }
                }
                .scrollTargetLayout()
            }
            // The default threshold never reports a row that is taller than two screens.
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { position.visibleRows = Set($0) }
            .safeAreaInset(edge: .bottom) {
                if progress.total > 0 {
                    ProgressBar(progress: progress, baseName: review.item?.changes?.baseName ?? "HEAD") {
                        scroll($0, proxy)
                    }
                }
            }
        }
        .overlay { EmptyChangesView(review: review) }
        .refreshable { await review.refresh() }
        .refreshesOnOpen { await review.refresh() }
        .onChange(of: review.files, initial: true) { review.filesChanged() }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let error = review.item?.error, !review.files.isEmpty { OutdatedBanner(error: error) }
        }
        .toolbar {
            Menu("更多", systemImage: "ellipsis.circle") {
                Button("全部展開", systemImage: "rectangle.expand.vertical") { review.expandAll() }
                Button("收合已 review", systemImage: "rectangle.compress.vertical") { review.collapseReviewed() }
            }
        }
    }

    private func scroll(_ direction: ReviewModel.Direction, _ proxy: ScrollViewProxy) {
        guard let row = review.fileRow(direction, from: position.visibleRows) else { return }
        withAnimation { proxy.scrollTo(row.id, anchor: .top) }
    }
}

private struct EmptyChangesView: View {
    let review: ReviewModel

    var body: some View {
        if review.files.isEmpty {
            if let error = review.item?.error {
                ContentUnavailableView(error.message, systemImage: "exclamationmark.triangle")
            } else if review.item?.changes == nil {
                ProgressView()
            } else {
                ContentUnavailableView("沒有變更", systemImage: "checkmark.circle")
            }
        }
    }
}

private struct OutdatedBanner: View {
    let error: ClientError

    var body: some View {
        Label("未更新：\(error.message)", systemImage: "exclamationmark.triangle")
            .font(.footnote)
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(.yellow.opacity(0.2))
            .background(.bar)
    }
}

private struct ProgressBar: View {
    let progress: ReviewProgress
    let baseName: String
    let move: (ReviewModel.Direction) -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(progress.reviewed) / \(progress.total) 個檔案 · 對比 \(baseName)")
                    .font(.footnote.monospacedDigit())
                    .lineLimit(1)
                ProgressView(value: Double(progress.reviewed), total: Double(progress.total))
            }
            HStack(spacing: 0) {
                IconButton(label: "上一個檔案", image: "chevron.up") { move(.previous) }
                IconButton(label: "下一個檔案", image: "chevron.down") { move(.next) }
            }
        }
        .padding(.leading)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
