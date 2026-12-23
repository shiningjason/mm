import MMServer
import SwiftUI

struct MainView: View {
    @Bindable var model: MacModel

    var body: some View {
        TabView {
            Tab("連線", systemImage: "iphone.and.arrow.forward") { ConnectionView(model: model) }
            Tab("專案", systemImage: "folder") { ProjectsView(model: model) }
        }
        .frame(minWidth: 520, minHeight: 480)
        .task { await model.refresh() }
        .alert(
            "發生錯誤", isPresented: Binding(get: { model.actionError != nil }, set: { _ in model.actionError = nil })
        ) {
        } message: {
            Text(model.actionError ?? "")
        }
    }
}

private struct ConnectionView: View {
    @Bindable var model: MacModel
    @State private var revoking: Device?

    var body: some View {
        Form {
            if let problem = model.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
            Section("Tailscale") {
                TailscaleRow(status: model.tailscale)
                Button("重新檢查") { Task { await model.refresh() } }
            }
            Section("配對 iPhone") { PairingRow(model: model) }
            Section("已配對的裝置") {
                if model.devices.isEmpty { Text("尚未配對任何裝置").foregroundStyle(.secondary) }
                ForEach(model.devices) { device in
                    LabeledContent {
                        Button("移除", role: .destructive) { revoking = device }
                    } label: {
                        Text(device.name)
                        Text("配對於 \(device.pairedAt.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
            }
            Section {
                Toggle("登入時開啟", isOn: $model.opensAtLogin)
            } footer: {
                Text("Mac 睡眠時手機無法連線。").foregroundStyle(.secondary)
            }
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
    }
}

private struct TailscaleRow: View {
    let status: TailscaleStatus?

    var body: some View {
        switch status {
        case nil: ProgressView().controlSize(.small)
        case .notInstalled: Label("尚未安裝 Tailscale", systemImage: "xmark.circle")
        case .notRunning: Label("Tailscale 未連線，請先開啟並登入", systemImage: "xmark.circle")
        case .notServing: command("在終端機執行這個指令，讓你的其他裝置能連到 mm：", TailscaleStatus.serveCommand(port: MacModel.port))
        case .publicFunnel:
            Label("mm 目前公開在網際網路上，已停止配對。請關閉這個位址的 Tailscale Funnel。", systemImage: "exclamationmark.octagon")
                .foregroundStyle(.red)
        case .ready(let url):
            Label(url.host() ?? "", systemImage: "checkmark.circle").foregroundStyle(.green)
        }
    }

    private func command(_ text: String, _ command: String) -> some View {
        VStack(alignment: .leading) {
            Text(text)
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
            VStack(alignment: .leading) {
                HStack(alignment: .top) {
                    QRCode(text: pairing.url.absoluteString).frame(width: 180, height: 180)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("用 iPhone 的相機掃描，再於 mm 確認配對。")
                        Text("剩餘 \(Text(timerInterval: Date.now...max(.now, pairing.expiresAt)))，只能使用一次。")
                            .foregroundStyle(.secondary)
                        ShareLink("用 AirDrop 傳送連結", item: pairing.url)
                    }
                }
            }
            .task(id: pairing) { await model.watchPairing() }
        } else {
            Button("顯示配對 QR code") { Task { await model.startPairing() } }
                .disabled(!isReady)
        }
    }

    private var isReady: Bool {
        guard case .ready = model.tailscale else { return false }
        return model.problem == nil
    }
}
