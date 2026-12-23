import MMClient
import MMCore
import SwiftUI

struct SettingsView: View {
    let model: PhoneModel
    let lock: AppLock
    @Binding var pendingLink: PairingLink?
    @Environment(\.dismiss) private var dismiss
    @State private var removing: PairedMac?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(model.macs) { mac in
                        LabeledContent {
                            Button("移除", role: .destructive) { removing = mac }
                        } label: {
                            Text(mac.name)
                            Text(mac.server.host() ?? "")
                        }
                    }
                    PasteButton(payloadType: String.self) { strings in
                        let link = strings.first.flatMap { URL(string: $0) }.flatMap { PairingLink(url: $0) }
                        Task { @MainActor in use(link) }
                    }
                } header: {
                    Text("Mac")
                } footer: {
                    Text("在 Mac 的 mm 顯示 QR code，再用 iPhone 的相機掃描。也可以在這裡貼上配對連結。")
                }
                Section {
                    Toggle(
                        "使用 Face ID 鎖定",
                        isOn: Binding(get: { lock.isEnabled }, set: { value in Task { await lock.setEnabled(value) } }))
                }
                if model.saveFailed {
                    Label("無法儲存 review 進度，請檢查 iPhone 的儲存空間", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .confirmationDialog(
                "移除「\(removing?.name ?? "")」？",
                isPresented: Binding(get: { removing != nil }, set: { _ in removing = nil }),
                titleVisibility: .visible, presenting: removing
            ) { mac in
                Button("移除", role: .destructive) {
                    do { try model.remove(mac) } catch { self.error = error.localizedDescription }
                }
            } message: { _ in
                Text("這台 Mac 的 review 進度也會刪除。")
            }
        }
    }

    private func use(_ link: PairingLink?) {
        guard let link else {
            error = "剪貼簿裡沒有有效的配對連結"
            return
        }
        dismiss()
        pendingLink = link
    }
}
