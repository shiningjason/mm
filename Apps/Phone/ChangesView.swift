import MMClient
import MMCore
import SwiftUI

/// All changes of a worktree in one column.
struct ChangesView: View {
    let review: ReviewModel
    let progress: (reviewed: Int, total: Int)
    @State private var position = Position()

    /// Not observed, because rebuilding the rows on every scroll step would make scrolling stutter.
    private final class Position {
        var visibleRows: Set<String> = []
    }

    var body: some View {
        let rows = review.rows
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { ChangeRowView(row: $0, review: review) }
                }
                .scrollTargetLayout()
            }
            // The default threshold never reports a row that is taller than two screens.
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { position.visibleRows = Set($0) }
            .safeAreaInset(edge: .bottom) { if progress.total > 0 { bottomBar(rows, proxy) } }
        }
        .overlay { emptyView }
        .refreshable { await review.refresh() }
        .task { await review.refresh() }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let error = review.item?.error, !review.files.isEmpty {
                Label("未更新：\(error.message)", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(.yellow.opacity(0.2))
                    .background(.bar)
            }
        }
        .toolbar {
            Menu("更多", systemImage: "ellipsis.circle") {
                Button("全部展開", systemImage: "rectangle.expand.vertical") { review.expandAll() }
                Button("收合已 review", systemImage: "rectangle.compress.vertical") { review.collapseReviewed() }
            }
        }
    }

    @ViewBuilder private var emptyView: some View {
        if let error = review.item?.error, review.files.isEmpty {
            ContentUnavailableView(error.message, systemImage: "exclamationmark.triangle")
        } else if review.item?.changes == nil {
            ProgressView()
        } else if review.files.isEmpty {
            ContentUnavailableView("沒有變更", systemImage: "checkmark.circle")
        }
    }

    private func bottomBar(_ rows: [ChangeRow], _ proxy: ScrollViewProxy) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(progress.reviewed) / \(progress.total) 個檔案 · 對比 \(review.item?.changes?.baseName ?? "HEAD")")
                    .font(.footnote.monospacedDigit())
                    .lineLimit(1)
                ProgressView(value: Double(progress.reviewed), total: Double(progress.total))
            }
            Button("上一個檔案", systemImage: "chevron.up") { move(-1, rows, proxy) }
            Button("下一個檔案", systemImage: "chevron.down") { move(1, rows, proxy) }
        }
        .labelStyle(.iconOnly)
        .padding()
        .background(.bar)
    }

    private func move(_ step: Int, _ rows: [ChangeRow], _ proxy: ScrollViewProxy) {
        let top = rows.firstIndex { position.visibleRows.contains($0.id) } ?? 0
        let files = rows.indices.filter { rows[$0].isFile }
        let target = step > 0 ? files.first { $0 > top } : files.last { $0 < top }
        guard let target else { return }
        withAnimation { proxy.scrollTo(rows[target].id, anchor: .top) }
    }
}

private struct ChangeRowView: View {
    let row: ChangeRow
    let review: ReviewModel

    var body: some View {
        switch row.content {
        case .directory(let directory, let depth):
            header(depth: depth, isExpanded: review.isExpanded(directory)) {
                review.setExpanded(!review.isExpanded(directory), directory)
            } label: {
                Label(directory.name, systemImage: "folder").lineLimit(1).truncationMode(.head)
            } check: {
                let state = review.state(of: directory)
                CheckButton(
                    image: state == .all ? "checkmark.square.fill" : state == .partial ? "minus.square" : "square",
                    label: "整個目錄標為已 review", isOn: state == .all
                ) { review.toggle(directory) }
            }
        case .file(let file, let depth):
            header(depth: depth, isExpanded: review.isExpanded(file)) {
                review.setExpanded(!review.isExpanded(file), file)
            } label: {
                FileLabel(file: file, state: review.state(of: file))
            } check: {
                let isReviewed = review.state(of: file) == .reviewed
                CheckButton(
                    image: isReviewed ? "checkmark.square.fill" : "square", label: "標為已 review", isOn: isReviewed
                ) { review.toggle(file) }
            }
        case .hidden(let kind): note(kind.message ?? "")
        case .unchanged: note("內容沒有變更")
        case .failed(let file, let error):
            HStack {
                note(error.message)
                Button("重試") { review.retry(file) }.font(.footnote)
            }
        case .loading(let file):
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding()
                .task(id: file.fingerprint) { await review.loadDiff(of: file) }
        case .hunk(let header):
            Text(header)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.blue.opacity(0.08))
        case .line(let line, let tokens): DiffLineView(line: line, tokens: tokens)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).padding()
    }

    private func header(
        depth: Int, isExpanded: Bool, toggle: @escaping () -> Void, @ViewBuilder label: () -> some View,
        @ViewBuilder check: () -> some View
    ) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button(action: toggle) {
                    HStack {
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .foregroundStyle(.secondary)
                        label()
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? "已展開" : "已收合")
                check()
            }
            .font(.subheadline)
            .padding(.leading, 12 + CGFloat(min(depth, 4)) * 12)
            .padding(.trailing, 4)
        }
        .background(Color(.secondarySystemBackground))
    }
}

private struct FileLabel: View {
    let file: FileChange
    let state: ReviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(file.path.split(separator: "/").last.map(String.init) ?? file.path)
                .lineLimit(1)
                .truncationMode(.middle)
                .strikethrough(file.status == .deleted)
            if let oldPath = file.oldPath {
                Text("原為 \(oldPath)").font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            HStack {
                Text(statusName).foregroundStyle(.secondary)
                LineCounts(additions: file.additions, deletions: file.deletions)
                if state == .changedSinceReview {
                    Text("review 後又有變更").foregroundStyle(.orange)
                }
            }
            .font(.caption)
        }
    }

    private var statusName: String {
        switch file.status {
        case .added: "新增"
        case .modified: "修改"
        case .deleted: "刪除"
        case .renamed: "重新命名"
        }
    }
}

private struct CheckButton: View {
    let image: String
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button {
            withAnimation { action() }
        } label: {
            Image(systemName: image).font(.title3).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
