import MMClient
import MMCore
import SwiftUI

/// Draws any kind of row of the changes screen.
struct ChangeRowView: View {
    let row: ChangeRow
    let review: ReviewModel

    var body: some View {
        switch row.content {
        case .directory(let directory, let depth): DirectoryRow(directory: directory, depth: depth, review: review)
        case .file(let file, let depth): FileRow(file: file, depth: depth, review: review)
        case .hidden(let kind): NoteView(text: kind.message ?? "")
        case .unchanged: NoteView(text: "內容沒有變更")
        case .failed(let file, let error):
            HStack {
                NoteView(text: error.message)
                Button("重試") { review.retry(file) }.font(.footnote)
            }
        case .loading(let file):
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding()
                .task(id: file.fingerprint) { await review.loadDiff(of: file) }
        case .hunk(let header): HunkHeaderView(header: header)
        case .line(let line, let tokens): DiffLineView(line: line, tokens: tokens)
        }
    }
}

private struct DirectoryRow: View {
    let directory: ChangeTree
    let depth: Int
    let review: ReviewModel

    var body: some View {
        let state = review.state(of: directory)
        let isExpanded = review.isExpanded(directory)
        ExpandableRow(depth: depth, isExpanded: isExpanded) {
            review.setExpanded(directory, to: !isExpanded)
        } label: {
            Label(directory.name, systemImage: "folder").lineLimit(1).truncationMode(.head)
        } check: {
            CheckButton(
                image: state == .all ? "checkmark.square.fill" : state == .partial ? "minus.square" : "square",
                label: "整個目錄標為已 review", isOn: state == .all
            ) { review.toggle(directory) }
        }
    }
}

private struct FileRow: View {
    let file: FileChange
    let depth: Int
    let review: ReviewModel

    var body: some View {
        let state = review.state(of: file)
        let isExpanded = review.isExpanded(file)
        ExpandableRow(depth: depth, isExpanded: isExpanded) {
            review.setExpanded(file, to: !isExpanded)
        } label: {
            FileLabel(file: file, state: state)
        } check: {
            CheckButton(
                image: state == .reviewed ? "checkmark.square.fill" : "square",
                label: "標為已 review", isOn: state == .reviewed
            ) { review.toggle(file) }
        }
    }
}

private struct ExpandableRow<RowLabel: View, Check: View>: View {
    /// Deeper rows stop moving right, so that names keep enough room.
    private static var maxIndentedDepth: Int { 4 }

    let depth: Int
    let isExpanded: Bool
    let toggle: () -> Void
    @ViewBuilder let label: RowLabel
    @ViewBuilder let check: Check

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                Button(action: toggle) {
                    HStack {
                        Image(systemName: "chevron.right")
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .foregroundStyle(.secondary)
                        label
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(isExpanded ? "已展開" : "已收合")
                check
            }
            .font(.subheadline)
            .padding(.leading, 12 + CGFloat(min(depth, Self.maxIndentedDepth)) * 12)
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
                LineCountsView(additions: file.additions, deletions: file.deletions)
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
        IconButton(label: label, image: image) { withAnimation { action() } }
            .font(.title3)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct HunkHeaderView: View {
    let header: String

    var body: some View {
        Text(header)
            .font(.caption2.monospaced())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.blue.opacity(0.08))
    }
}

private struct NoteView: View {
    let text: String

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).padding()
    }
}
