import SwiftUI

/// A button that shows only an icon, large enough to tap.
struct IconButton: View {
    let label: String
    let image: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: image).frame(width: 44, height: 44).contentShape(.rect)
        }
        .accessibilityLabel(label)
    }
}
