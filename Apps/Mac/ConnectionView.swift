import MMHost
import SwiftUI

/// Everything needed for a phone to connect: the server, Tailscale and pairing.
struct ConnectionView: View {
    let model: MacModel
    @State private var revoking: PairedDevice?

    var body: some View {
        Form {
            if let problem = model.problem {
                Label(problem.message, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            Section("Tailscale") {
                TailscaleRow(status: model.tailscale)
                Button("重新檢查") { Task { await model.refresh() } }
            }
            Section("配對 iPhone") { PairingRow(model: model) }
            DevicesSection(devices: model.devices) { revoking = $0 }
            LoginSection()
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "移除「\(revoking?.name ?? "")」？",
            isPresented: Binding(get: { revoking != nil }, set: { _ in revoking = nil }),
            presenting: revoking
        ) { device in
            Button("移除", role: .destructive) { Task { await model.revoke(device) } }
        } message: { _ in
            Text("這台裝置會立刻無法讀取這部 Mac，要再使用必須重新配對。")
        }
        .errorAlert(model.actionError?.message) { model.dismissError() }
    }
}

private struct TailscaleRow: View {
    let status: MacModel.Tailscale?

    var body: some View {
        switch status {
        case nil: ProgressView().controlSize(.small)
        case .notInstalled: Label("尚未安裝 Tailscale", systemImage: "xmark.circle")
        case .notRunning: Label("Tailscale 未連線，請先開啟並登入", systemImage: "xmark.circle")
        case .notServing(let command): ServeCommandView(command: command)
        case .publicFunnel:
            Label("mm 目前公開在網際網路上，已停止配對。請關閉這個位址的 Tailscale Funnel。", systemImage: "exclamationmark.octagon")
                .foregroundStyle(.red)
        case .ready(let url):
            Label(url.host() ?? "", systemImage: "checkmark.circle").foregroundStyle(.green)
        }
    }
}

private struct ServeCommandView: View {
    let command: String

    var body: some View {
        VStack(alignment: .leading) {
            Text("在終端機執行這個指令，讓你的其他裝置能連到 mm：")
            HStack {
                Text(command).font(.body.monospaced()).textSelection(.enabled)
                Button("拷貝") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
            }
        }
    }
}

private struct PairingRow: View {
    let model: MacModel

    var body: some View {
        if let pairing = model.pairing {
            HStack(alignment: .top) {
                QRCodeView(text: pairing.url.absoluteString).frame(width: 180, height: 180)
                VStack(alignment: .leading, spacing: 8) {
                    Text("用 iPhone 的相機掃描，再於 mm 確認配對。")
                    Text("剩餘 \(Text(timerInterval: Date.now...max(.now, pairing.expiresAt)))，只能使用一次。")
                        .foregroundStyle(.secondary)
                    ShareLink("用 AirDrop 傳送連結", item: pairing.url)
                }
            }
            .task(id: pairing) { await model.watchPairing() }
        } else {
            Button("顯示配對 QR code") { Task { await model.startPairing() } }
                .disabled(!model.canPair)
        }
    }
}

private struct DevicesSection: View {
    let devices: [PairedDevice]
    let revoke: (PairedDevice) -> Void

    var body: some View {
        Section("已配對的裝置") {
            if devices.isEmpty { Text("尚未配對任何裝置").foregroundStyle(.secondary) }
            ForEach(devices) { device in
                LabeledContent {
                    Button("移除", role: .destructive) { revoke(device) }
                } label: {
                    Text(device.name)
                    Text("配對於 \(device.pairedAt.formatted(date: .abbreviated, time: .shortened))")
                }
            }
        }
    }
}

private struct LoginSection: View {
    @State private var loginItem = LoginItem()

    var body: some View {
        Section {
            Toggle(
                "登入時開啟",
                isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled(to: $0) })
            )
            // On the row, because SwiftUI may repeat a section's modifiers for each of its rows.
            .onAppear { loginItem.refresh() }
            .errorAlert(loginItem.error.map { "無法變更登入時開啟：\($0)" }) { loginItem.dismissError() }
        } footer: {
            Text("Mac 睡眠時手機無法連線。").foregroundStyle(.secondary)
        }
    }
}
