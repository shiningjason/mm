import CryptoKit
import Foundation
import MMGit

// Development tool for checking scan and diff results against real repos.
let roots = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard !roots.isEmpty else {
    print("用法：mm-inspect <目錄>...")
    exit(2)
}

let git = GitRunner()
let reader = WorktreeReader(git: git, fingerprintKey: SymmetricKey(size: .bits256))
let result = await RepoScanner(git: git).scan(roots: roots)
for worktree in result.worktrees {
    let summary = worktree.summary
    let title = "\(summary.repoName)/\(summary.name) [\(summary.branch ?? "detached")]"
    do {
        let snapshot = try await reader.snapshot(of: worktree.url)
        let added = snapshot.files.reduce(0) { $0 + $1.change.additions }
        let deleted = snapshot.files.reduce(0) { $0 + $1.change.deletions }
        print("\(title) vs \(snapshot.base.name ?? "HEAD"): \(snapshot.files.count) 個檔案 +\(added) -\(deleted)")
    } catch {
        print("\(title): 失敗 \(error)")
    }
}
for failure in result.failures { print("無法讀取：\(failure)") }
