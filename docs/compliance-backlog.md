# 功能程式合併前要修正的項目

這份清單是用 `docs/architecture.md` 與 `docs/code-style.md` 檢驗 `feat/mobile-worktree-review` 分支（commit `150a925`，2026-12-31）的結果。規範先合併到 `main`，功能分支接上之後依這份清單修正，再合併。

每修正一項就把它從這裡移除。全部完成後刪除這個檔案，以及 `docs/architecture.md` 第 8 節。

## 怎麼確認

```bash
./scripts/lint.sh
```

第 2 節的項目都由這個指令檢查，全部修完才會出現 `Lint passed.`。第 1、3 節的項目腳本檢查不到，要在 review 時確認。

## 1. 架構

依建議的順序排列，前面的會影響後面的檔案位置。

| # | 問題 | 違反 | 修正方式 |
|---|---|---|---|
| A1 | `Apps/Mac/MacModel.swift` 含有啟動伺服器、掃描、設定、配對的流程，沒有被 `swift test` 涵蓋，並且 import `Hummingbird`、`MMGit`、`MMServer` | 邊界規則 1、7 | 在 `Package.swift` 新增 `MMHost` target（相依 `MMCore`、`MMServer`），把流程移過去成為可測試的 `…Model`。`MMServer` 提供啟動伺服器的方法，讓 `MMHost` 不需要 import `Hummingbird`。Mac 畫面要顯示的資料由 `MMHost` 提供自己的型別，不直接露出 `MMGit` 的 `OpenWorktree`。登入時開啟（`ServiceManagement`）留在 `Apps/Mac`，包成一個小型別 |
| A2 | `Apps/Mac/MainView.swift` import `MMServer` | 邊界規則 1 | A1 完成後改用 `MMHost` 的型別 |
| A3 | `Apps/Phone` 的 `DirectoryView`、`SourceView` 直接持有 `APIClient`，並在 View 內做語法上色 | P4、邊界規則 7 | 在 `MMClient` 新增檔案瀏覽的 `…Model`，負責讀取、上色、錯誤與重試。View 只讀取它的狀態 |
| A4 | `PhoneModel.client(for:)` 是 `public`，讓畫面能拿到轉接層 | 邊界規則 2 | A3 完成後改為內部方法 |
| A5 | `PatchParser`、`PatchSection` 在 `MMCore`，但只有 `MMGit` 使用 | 邊界規則 4 | 連同測試移到 `MMGit` |
| A6 | `WorktreeLibrary` 的快取到期、`DeviceStore` 的配對時間、`MacModel` 的配對到期直接呼叫 `Date()` | 邊界規則 10 | 比照 `PairingCodes`，由 `init` 傳入時鐘 |
| A7 | `MMGit/WorktreeReader.swift` 的錯誤訊息與 `mm-inspect` 的輸出含中文 | 邊界規則 3 | 改為英文 |
| A8 | `TailscaleStatus` 為了執行行程而依賴 `MMGit` 的 `CommandRunner` | P2 | 不用修。若之後出現第三個使用者，再把 `CommandRunner` 獨立成模組 |

## 2. 檔案組織

以下是 `scripts/check_structure.py` 的輸出。修正方式依 `docs/code-style.md` 第 1 節：各自一個檔案、巢狀、或標 `private`，三選一。

搬動時注意：

- `Apps/mm.xcodeproj` 使用與資料夾同步的群組，新增或搬動 `Apps/` 內的檔案不需要修改專案檔。
- `Sources/` 內的檔案搬動不需要修改 `Package.swift`。
- `Models.swift` 與 `API.swift` 拆開後，依功能放進子目錄（例如 `Changes/`、`Worktrees/`、`Pairing/`），不要建立 `Models/`。
- 只屬於某個型別的小型別優先改成巢狀，例如 `CommandRunner` 的錯誤與輸出。巢狀會改變型別名稱，呼叫端要一起改。
- 擴充其他型別的程式搬到 `型別+功能.swift`，例如 `View+RefreshOnOpen.swift`、`ClientError+Message.swift`。

```
Apps/Mac/MacModel.swift: more than one top-level type: Project, ActivePairing, MacModel
Apps/Mac/MacModel.swift: must not import Hummingbird
Apps/Mac/MacModel.swift: must not import MMGit
Apps/Mac/MacModel.swift: must not import MMServer
Apps/Mac/MainView.swift: must not import MMServer
Apps/Phone/AppLock.swift: extension of View belongs in a file named View+Feature.swift
Apps/Phone/CodeText.swift: extension of Text belongs in a file named Text+Feature.swift
Apps/Phone/CodeText.swift: more than one top-level type: DiffLineView, CodeLine
Apps/Phone/FilesView.swift: file must be named after its type DirectoryView
Apps/Phone/HomeView.swift: extension of ClientError belongs in a file named ClientError+Feature.swift
Apps/Phone/HomeView.swift: extension of ContentKind belongs in a file named ContentKind+Feature.swift
Apps/Phone/HomeView.swift: extension of View belongs in a file named View+Feature.swift
Apps/Phone/HomeView.swift: more than one top-level type: HomeView, LineCounts
Sources/MMClient/APIClient.swift: more than one top-level type: ClientError, APIClient
Sources/MMClient/PhoneModel.swift: more than one top-level type: WorktreeItem, PhoneModel
Sources/MMClient/ReviewLedger.swift: more than one top-level type: ReviewState, ReviewLedger
Sources/MMClient/Storage.swift: more than one top-level type: PairedMac, SavedState, PhoneStorage, DeviceStorage
Sources/MMClient/SyntaxHighlighter.swift: more than one top-level type: SyntaxToken, SyntaxHighlighter
Sources/MMCore/API.swift: more than one top-level type: API, PairRequest, PairResponse, WorktreesResponse, ChangesResponse, ErrorResponse
Sources/MMCore/Models.swift: file name does not say what the file holds
Sources/MMCore/Models.swift: more than one top-level type: ChangeStatus, ContentKind, FileChange, DiffLine, DiffHunk, FileDiff, WorktreeSummary, TreeEntry, FileContent
Sources/MMCore/PatchParser.swift: more than one top-level type: PatchSection, PatchParser
Sources/MMGit/BaseResolver.swift: more than one top-level type: DiffBase, BaseResolver
Sources/MMGit/CommandRunner.swift: more than one top-level type: CommandError, CommandOutput, CommandRunner, TemporaryDirectory
Sources/MMGit/RepoScanner.swift: more than one top-level type: OpenWorktree, ScanResult, RepoScanner
Sources/MMGit/WorktreeFiles.swift: more than one top-level type: FileAccessError, WorktreeFiles
Sources/MMGit/WorktreeReader.swift: more than one top-level type: WorktreeSnapshot, WorktreeReader
Sources/MMGit/WorktreeReader.swift: text in Sources must be English
Sources/MMServer/DeviceStore.swift: more than one top-level type: Device, DeviceStore
Sources/MMServer/Middleware.swift: extension of Response belongs in a file named Response+Feature.swift
Sources/MMServer/Middleware.swift: more than one top-level type: APIError, ResponseMiddleware, TailscaleMiddleware, DeviceMiddleware
Sources/MMServer/WorktreeLibrary.swift: more than one top-level type: LibraryConfiguration, WorktreeLibrary
Sources/mm-inspect/main.swift: text in Sources must be English
```

## 3. 寫法

| # | 問題 | 位置 | 修正方式 |
|---|---|---|---|
| S1 | Bool 參數沒有標籤，呼叫端出現看不出意義的 `true` | `ReviewModel.setExpanded(_:_:)`、`ReviewModel.setReviewed(_:_:)`、`PhoneModel.setReviewed(_:_:in:)`、`ReviewLedger.setReviewed(_:_:in:)`、`MacModel.setOpen(_:_:)`、`AppLock.setEnabled(_:)` | 加上標籤或拆成兩個方法，見 `docs/code-style.md` 第 2 節 |
| S2 | `public` 的方法回傳 tuple | `PhoneModel.progress(of:)` | 定義有名字的型別 |
| S3 | 多數測試使用 `@testable import` | `Tests/MMCoreTests`、`Tests/MMGitTests`、`Tests/ScenarioTests/TailscaleStatusTests.swift` | 只有單獨測試純邏輯的檔案保留，其餘改為 `import`，並從公開介面測試 |

修正第 2 節時，一併對照 `docs/code-style.md` 的大小上限、型別內的順序與 SwiftUI 各項，這些沒有逐檔列出。
