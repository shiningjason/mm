import MMClient
import SwiftUI

/// One line of source code with its number.
struct CodeLineView: View {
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
