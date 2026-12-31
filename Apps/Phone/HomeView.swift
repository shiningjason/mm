import MMClient
import SwiftUI
import UIKit

/// All worktrees of all paired Macs.
struct HomeView: View {
    let model: PhoneModel
    let lock: AppLock
    @State private var pairing: PairingModel
    @State private var showsSettings = false

    init(model: PhoneModel, lock: AppLock) {
        self.model = model
        self.lock = lock
        _pairing = State(initialValue: PairingModel(phone: model))
    }

    var body: some View {
        NavigationStack {
            WorktreeList(model: model)
                .toolbar {
                    if pairing.isPairing { ProgressView() }
                    Button("設定", systemImage: "gearshape") { showsSettings = true }
                }
        }
        .covered(by: lock)
        // On the stack rather than the list, so that going back from a worktree does not refresh again.
        .refreshesOnOpen { await model.refresh() }
        .sheet(isPresented: $showsSettings) {
            SettingsView(model: model, lock: lock, pairing: pairing).covered(by: lock)
        }
        .onOpenURL { url in
            showsSettings = false
            pairing.open(url)
        }
        .alert(
            "與這台 Mac 配對？",
            isPresented: lock.isPresenting(pairing.pendingLink) { pairing.dismissLink() },
            presenting: pairing.pendingLink
        ) { link in
            Button("配對") { Task { await pairing.pair(with: link, deviceName: UIDevice.current.name) } }
            Button("取消", role: .cancel) {}
        } message: { link in
            Text(link.server.host() ?? "")
        }
        .alert(
            "無法配對", isPresented: lock.isPresenting(pairing.failure) { pairing.dismissFailure() }
        ) {
        } message: {
            Text(pairing.failure?.message ?? "")
        }
    }
}

private struct WorktreeList: View {
    let model: PhoneModel

    var body: some View {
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
        .overlay { if model.items.isEmpty { EmptyHomeView(model: model) } }
        .refreshable { await model.refresh() }
        .navigationTitle("Worktree")
        .navigationDestination(for: String.self) { WorktreeView(phone: model, itemID: $0) }
    }
}

private struct EmptyHomeView: View {
    let model: PhoneModel

    var body: some View {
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
}

private struct WorktreeRow: View {
    let item: WorktreeItem
    let progress: ReviewProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.summary.branch ?? item.summary.name).font(.headline).lineLimit(2)
            Text("\(item.summary.repoName) · \(item.mac.name)").font(.subheadline).foregroundStyle(.secondary)
            WorktreeStatus(item: item, progress: progress)
            if let error = item.error {
                Label(
                    item.changes == nil ? error.message : "未更新：\(error.message)",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.footnote)
                .foregroundStyle(.orange)
            }
        }
        // By default the separator starts at the row's last label.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
}

private struct WorktreeStatus: View {
    let item: WorktreeItem
    let progress: ReviewProgress

    var body: some View {
        HStack {
            if item.changes == nil {
                if item.error == nil { ProgressView() }
            } else if progress.total == 0 {
                Text("沒有變更")
            } else {
                LineCountsView(additions: item.additions, deletions: item.deletions)
                Spacer()
                Label("\(progress.reviewed) / \(progress.total)", systemImage: "checkmark.circle")
            }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(.secondary)
    }
}
