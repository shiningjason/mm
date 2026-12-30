import MMHost
import SwiftUI

/// Which folders and projects phones can read.
struct ProjectsView: View {
    let model: ProjectsModel

    var body: some View {
        Form {
            FoldersSection(model: model)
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
        .errorAlert(model.saveError.map { "無法儲存設定：\($0)" }) { model.dismissError() }
    }
}

private struct FoldersSection: View {
    let model: ProjectsModel
    @State private var isChoosing = false

    var body: some View {
        Section {
            ForEach(model.folders) { folder in
                LabeledContent {
                    Button("移除") { Task { await model.removeFolder(folder) } }
                } label: {
                    Text((folder.url.path as NSString).abbreviatingWithTildeInPath)
                    if !folder.isReadable {
                        Text("無法讀取。請確認目錄存在，並在「系統設定 › 隱私權與安全性 › 檔案與檔案夾」允許 mm。")
                            .foregroundStyle(.red)
                    }
                }
            }
            Button("加入目錄…") { isChoosing = true }
                .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true) {
                    if case .success(let urls) = $0 { Task { await model.addFolders(urls) } }
                }
        } header: {
            Text("開放的目錄")
        } footer: {
            Text("裡面的 git 專案都會開放給已配對的手機讀取，之後新增的也是。").foregroundStyle(.secondary)
        }
    }
}

private struct ProjectRow: View {
    let model: ProjectsModel
    let project: Project
    @State private var mainBranch = ""

    var body: some View {
        DisclosureGroup {
            ForEach(project.worktrees) { worktree in
                LabeledContent(worktree.branch ?? "detached", value: worktree.path)
            }
            TextField("主分支", text: $mainBranch, prompt: Text("自動判斷"))
                .onSubmit { Task { await model.setMainBranch(of: project, to: mainBranch) } }
                .onAppear { mainBranch = project.mainBranch ?? "" }
        } label: {
            Toggle(project.name, isOn: isOpen)
        }
    }

    private var isOpen: Binding<Bool> {
        Binding {
            project.isOpen
        } set: { isOpen in
            Task { await model.setOpen(project, to: isOpen) }
        }
    }
}
