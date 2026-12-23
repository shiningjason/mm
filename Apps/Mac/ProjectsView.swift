import SwiftUI

struct ProjectsView: View {
    let model: MacModel
    @State private var isChoosing = false

    var body: some View {
        Form {
            Section {
                ForEach(model.configuration.roots, id: \.self) { root in
                    LabeledContent {
                        Button("移除") { Task { await model.removeRoot(root) } }
                    } label: {
                        Text((root.path as NSString).abbreviatingWithTildeInPath)
                        if model.unreadableRoots.contains(root) {
                            Text("無法讀取。請確認目錄存在，並在「系統設定 › 隱私權與安全性 › 檔案與檔案夾」允許 mm。")
                                .foregroundStyle(.red)
                        }
                    }
                }
                Button("加入目錄…") { isChoosing = true }
            } header: {
                Text("開放的目錄")
            } footer: {
                Text("裡面的 git 專案都會開放給已配對的手機讀取，之後新增的也是。").foregroundStyle(.secondary)
            }
            Section {
                ForEach(model.projects) { ProjectRow(model: model, project: $0) }
                ForEach(model.failures, id: \.self) { path in
                    Label("無法讀取 \(path)", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if model.projects.isEmpty, !model.isScanning {
                    Text("沒有找到 git 專案").foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text("專案")
                    if model.isScanning { ProgressView().controlSize(.small) }
                }
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true) {
            if case .success(let urls) = $0 { Task { await model.addRoots(urls) } }
        }
    }
}

private struct ProjectRow: View {
    let model: MacModel
    let project: Project
    @State private var mainBranch = ""

    var body: some View {
        DisclosureGroup {
            ForEach(project.worktrees, id: \.summary.id) { worktree in
                LabeledContent(worktree.summary.branch ?? "detached", value: worktree.url.path)
            }
            TextField("主分支", text: $mainBranch, prompt: Text("自動判斷"))
                .onSubmit { Task { await model.setMainBranch(mainBranch, project) } }
                .onAppear { mainBranch = model.configuration.mainBranches[project.id] ?? "" }
        } label: {
            Toggle(project.name, isOn: isOpen)
        }
    }

    private var isOpen: Binding<Bool> {
        Binding {
            !model.configuration.excludedRepoIDs.contains(project.id)
        } set: { isOpen in
            Task { await model.setOpen(isOpen, project) }
        }
    }
}
