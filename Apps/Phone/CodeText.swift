import MMClient
import MMCore
import SwiftUI

extension Text {
    /// Laying out a minified file as one line would freeze the app.
    static let maxLength = 5000

    init(tokens: [SyntaxToken]) {
        var result = AttributedString()
        var remaining = Self.maxLength
        for token in tokens {
            let text = token.text.prefix(remaining)
            remaining -= text.count
            var part = AttributedString(text)
            part.foregroundColor =
                switch token.kind {
                case .plain: nil
                case .keyword: .purple
                case .string: .red
                case .number: .blue
                case .comment: .secondary
                }
            result += part
            if text.endIndex < token.text.endIndex {
                var note = AttributedString(" … 這一行太長，其餘未顯示")
                note.foregroundColor = .orange
                result += note
                break
            }
        }
        self.init(result)
    }
}

struct DiffLineView: View {
    let line: DiffLine
    let tokens: [SyntaxToken]

    var body: some View {
        switch line.kind {
        case .added: code(marker: "+", background: .green.opacity(0.15), prefix: "新增：")
        case .removed: code(marker: "−", background: .red.opacity(0.15), prefix: "刪除：")
        case .context: code(marker: " ", background: .clear, prefix: "")
        case .noNewline:
            Text("檔案結尾沒有換行").font(.caption2).foregroundStyle(.secondary).padding(.leading, 44)
        }
    }

    private func code(marker: String, background: Color, prefix: String) -> some View {
        CodeLine(number: line.newNumber ?? line.oldNumber, marker: marker, tokens: tokens)
            .background(background)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(prefix + line.text.prefix(Text.maxLength))
    }
}

struct CodeLine: View {
    let number: Int?
    let marker: String?
    let tokens: [SyntaxToken]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(number.map(String.init) ?? "")
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
                .frame(width: 36, alignment: .trailing)
            if let marker { Text(marker).foregroundStyle(.secondary) }
            Text(tokens: tokens).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.caption.monospaced())
        .padding(.trailing, 8)
        .padding(.vertical, 1)
    }
}
