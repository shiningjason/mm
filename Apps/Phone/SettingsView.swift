import MMClient
import SwiftUI

/// Paired Macs and the app lock.
struct SettingsView: View {
    let model: PhoneModel
    let lock: AppLock
    let pairing: PairingModel
    @Environment(\.dismiss) private var dismiss
    @State private var removing: PairedMac?
    @State private var settings: SettingsModel

    init(model: PhoneModel, lock: AppLock, pairing: PairingModel) {
        self.model = model
        self.lock = lock
        self.pairing = pairing
        _settings = State(initialValue: SettingsModel(phone: model))
    }

    var body: some View {
        NavigationStack {
            Form {
                MacsSection(macs: model.macs, remove: { removing = $0 }) {
                    // The home screen asks for confirmation, or says that the link is not valid.
                    dismiss()
                    pairing.open($0)
                }
                Section {
                    Toggle(
                        "使用 Face ID 鎖定",
                        isOn: Binding(
                            get: { lock.isEnabled }, set: { value in Task { await lock.setEnabled(to: value) } }))
                }
                if model.saveFailed {
                    Label("無法儲存 review 進度，請檢查 iPhone 的儲存空間", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
            .confirmationDialog(
                "移除「\(removing?.name ?? "")」？",
                isPresented: lock.isPresenting(removing) { removing = nil },
                titleVisibility: .visible, presenting: removing
            ) { mac in
                Button("移除", role: .destructive) { settings.remove(mac) }
            } message: { _ in
                Text("這台 Mac 的 review 進度也會刪除。")
            }
            .alert(
                "無法移除", isPresented: lock.isPresenting(settings.removeError) { settings.dismissRemoveError() }
            ) {
            } message: {
                Text(settings.removeError ?? "")
            }
        }
    }
}

private struct MacsSection: View {
    let macs: [PairedMac]
    let remove: (PairedMac) -> Void
    let paste: @MainActor (URL?) -> Void

    var body: some View {
        Section {
            ForEach(macs) { mac in
                LabeledContent {
                    Button("移除", role: .destructive) { remove(mac) }
                } label: {
                    Text(mac.name)
                    Text(mac.server.host() ?? "")
                }
            }
            PasteButton(payloadType: String.self) { strings in
                let link = strings.first.flatMap { URL(string: $0) }
                Task { @MainActor in paste(link) }
            }
        } header: {
            Text("Mac")
        } footer: {
            Text("在 Mac 的 mm 顯示 QR code，再用 iPhone 的相機掃描。也可以在這裡貼上配對連結。")
        }
    }
}
