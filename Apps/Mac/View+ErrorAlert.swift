import SwiftUI

extension View {
    /// Shows an alert while there is a message.
    func errorAlert(_ message: String?, dismiss: @escaping () -> Void) -> some View {
        alert("發生錯誤", isPresented: Binding(get: { message != nil }, set: { _ in dismiss() })) {
        } message: {
            Text(message ?? "")
        }
    }
}
