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
