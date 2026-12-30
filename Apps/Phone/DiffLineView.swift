import MMClient
import MMCore
import SwiftUI

/// One line of a diff, colored by whether it was added or removed.
struct DiffLineView: View {
    let line: DiffLine
    let tokens: [SyntaxToken]

    var body: some View {
        if line.kind == .noNewline {
            Text("檔案結尾沒有換行").font(.caption2).foregroundStyle(.secondary).padding(.leading, 44)
        } else {
            CodeLineView(number: line.newNumber ?? line.oldNumber, marker: marker, tokens: tokens)
                .background(background)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenPrefix + line.text.prefix(Text.maxLength))
        }
    }

    private var marker: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        case .context, .noNewline: " "
        }
    }

    private var background: Color {
        switch line.kind {
        case .added: .green.opacity(0.15)
        case .removed: .red.opacity(0.15)
        case .context, .noNewline: .clear
        }
    }

    private var spokenPrefix: String {
        switch line.kind {
        case .added: "新增："
        case .removed: "刪除："
        case .context, .noNewline: ""
        }
    }
}
