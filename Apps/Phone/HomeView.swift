import MMClient
import MMCore
import SwiftUI
import UIKit

struct HomeView: View {
    let model: PhoneModel
    let lock: AppLock
    @State private var pendingLink: PairingLink?
    @State private var pairingError: String?
    @State private var isPairing = false
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.macs) { mac in
                    if case .failed(let error) = model.connections[mac.id] {
                        Label(
                            "\(mac.name)：\(error.message)", systemImage: "desktopcomputer.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(.secondary)
                    }
                }
                ForEach(model.items) { item in
                    NavigationLink(value: item.id) { WorktreeRow(item: item, progress: model.progress(of: item)) }
                }
            }
            .overlay { if model.items.isEmpty { emptyView } }
            .refreshable { await model.refresh() }
            .navigationTitle("Worktree")
            .navigationDestination(for: String.self) { WorktreeView(phone: model, itemID: $0) }
            .toolbar {
                if isPairing { ProgressView() }
                Button("設定", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .covered(by: lock)
        .task { await model.refresh() }
        .sheet(isPresented: $showsSettings) {
            SettingsView(model: model, lock: lock, pendingLink: $pendingLink).covered(by: lock)
        }
        .onOpenURL { url in
            showsSettings = false
            pendingLink = PairingLink(url: url)
            if pendingLink == nil { pairingError = "這不是有效的配對連結" }
        }
        // Any website can open this link, so the user must confirm the address.
        .alert(
            "與這台 Mac 配對？", isPresented: Binding(get: { pendingLink != nil }, set: { _ in pendingLink = nil }),
            presenting: pendingLink
        ) { link in
            Button("配對") { Task { await pair(link) } }
            Button("取消", role: .cancel) {}
        } message: { link in
            Text(link.server.host() ?? "")
        }
        .alert(
            "無法配對", isPresented: Binding(get: { pairingError != nil }, set: { _ in pairingError = nil })
        ) {
        } message: {
            Text(pairingError ?? "")
        }
    }

    @ViewBuilder private var emptyView: some View {
        if model.macs.isEmpty {
            ContentUnavailableView(
                "尚未配對 Mac", systemImage: "qrcode.viewfinder",
                description: Text("在 Mac 開啟 mm 並顯示 QR code，再用 iPhone 的相機掃描。"))
        } else if model.connections.values.contains(.loading) {
            ProgressView()
        } else if model.connections.values.contains(.online) {
            ContentUnavailableView(
                "沒有開放的專案", systemImage: "folder", description: Text("在 Mac 的 mm 加入要開放的目錄。"))
        }
    }

    private func pair(_ link: PairingLink) async {
        isPairing = true
        defer { isPairing = false }
        do {
            try await model.pair(with: link, deviceName: UIDevice.current.name)
        } catch let error as ClientError {
            pairingError = error.message
        } catch {
            pairingError = error.localizedDescription
        }
    }
}

private struct WorktreeRow: View {
    let item: WorktreeItem
    let progress: (reviewed: Int, total: Int)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.summary.branch ?? item.summary.name).font(.headline).lineLimit(2)
            Text("\(item.summary.repoName) · \(item.mac.name)").font(.subheadline).foregroundStyle(.secondary)
            HStack {
                if let changes = item.changes {
                    if progress.total == 0 {
                        Text("沒有變更")
                    } else {
                        LineCounts(
                            additions: changes.files.reduce(0) { $0 + $1.additions },
                            deletions: changes.files.reduce(0) { $0 + $1.deletions })
                        Spacer()
                        Label("\(progress.reviewed) / \(progress.total)", systemImage: "checkmark.circle")
                    }
                } else if item.error == nil {
                    ProgressView()
                }
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            if let error = item.error {
                Label(
                    item.changes == nil ? error.message : "未更新：\(error.message)",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.footnote)
                .foregroundStyle(.orange)
            }
        }
    }
}

struct LineCounts: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("+\(additions)").foregroundStyle(.green)
            Text("−\(deletions)").foregroundStyle(.red)
        }
        .font(.footnote.monospacedDigit())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("新增 \(additions) 行，刪除 \(deletions) 行")
    }
}

extension ContentKind {
    /// Explains why there is no content, or nil for text.
    var message: String? {
        switch self {
        case .text: nil
        case .binary: "二進位檔案"
        case .sensitive: "敏感檔案，不顯示內容"
        case .tooLarge: "內容太大，無法顯示"
        case .unreadable: "Mac 沒有權限讀取這個檔案"
        }
    }
}

extension ClientError {
    var message: String {
        switch self {
        case .offline: "離線或正在睡眠"
        case .unpaired: "已取消配對，請重新配對"
        case .macOutdated: "版本不相容，請更新 Mac 的 mm"
        case .phoneOutdated: "版本不相容，請更新 iPhone 的 mm"
        case .server(.invalidPairingCode): "配對碼已失效，請在 Mac 重新顯示"
        case .server(.notFound): "已不存在"
        case .server(.timedOut): "讀取逾時，請再試一次"
        case .server(.tooLarge): "內容太大，無法顯示"
        case .server(.gitFailed): "git 讀取失敗"
        case .server, .invalidResponse: "發生錯誤，請再試一次"
        }
    }
}
