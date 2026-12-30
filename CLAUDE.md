# mm：在 iPhone 上 review 多台 Mac 的 worktree 變更

多台 Mac 各自跑 AI agent，用 iPhone 透過 Tailscale 查看每個 worktree 的變更與原始碼，並記錄 review 進度。Mac 端完全唯讀。最低版本為 macOS 15 與 iOS 18。

| 文件 | 內容 | 什麼時候讀 |
|---|---|---|
| `docs/architecture.md` | 模組邊界、相依方向、每種型別的角色、新程式碼放哪裡 | 每次開發前。已在下方引入 |
| `docs/code-style.md` | 檔案組織、命名、函式、狀態、錯誤、並行、SwiftUI、測試 | 每次寫或 review Swift 前。已在下方引入 |
| `docs/superpowers/specs/2026-12-23-mobile-worktree-review-design.md` | 產品行為、安全設計、API | 修改行為、API 或安全相關程式前 |
| `docs/superpowers/plans/` | 實作計畫，順序列在 `2026-12-23-git-core.md` | 接續開發時 |

規範的優先順序：使用者當下的指示，其次本檔案的「不可違反的規則」，再來是兩份規範文件，最後才是現有程式的寫法。**現有程式不是範本**，它尚未符合規範的地方列在 `docs/compliance-backlog.md`。

@docs/architecture.md

@docs/code-style.md

## 語言

- **原始碼一律英文**：識別字、註解、測試名稱、紀錄與錯誤訊息、腳本、設定檔。
- 唯一的例外是使用者在畫面上看到的文字，使用台灣繁體中文，而且只寫在 `Apps/`。
- Markdown 文件、commit 訊息、pull request 使用台灣繁體中文。

## 不可違反的規則

這些是產品的安全與資料保證，優先於任何寫法上的考量。做不到時停下來問，不要繞過。

1. **不寫入使用者的 repo**，包含 `.git` 內的檔案。需要改 index 時使用暫存副本。
2. **所有 git 指令都經過 `GitRunner`**。它負責停用會執行外部程式的設定、逾時與輸出上限，參數不經過 shell。
3. **讀取檔案都經過 `WorktreeFiles`**。不可直接用手機傳來的路徑開檔。
4. **敏感檔案只提供檔名**，diff 與原始碼都不提供內容。
5. **review 指紋不含行號**，只有位置移動時不可反勾。修改計算方式會讓手機上既有的進度全部失效。
6. 憑證、金鑰與配對碼不可寫入 repo 或紀錄。
7. **不放寬邊界來讓程式通過**：不新增模組、不 import 架構表以外的模組、不修改 `.swift-format`、不加 `// swift-format-ignore`、不用 `scripts/check_structure.py --update-baseline` 延後違規，除非使用者同意。

## 開發流程

1. 讀 `docs/architecture.md` 第 6 節，決定程式放在哪個模組、屬於哪種角色。找不到合適位置時先問。
2. 先寫一條會失敗的情境測試，再實作。
3. commit 前執行下方的 lint 與測試，兩者都必須通過。
4. 修改 `Apps/` 後在本機編譯兩個 app，因為 GitHub Actions 只跑 lint 與測試。
5. 修改到尚未符合規範的檔案時，新寫的部分依規範。既有的問題依 `docs/compliance-backlog.md` 修正，修正後把對應的項目從清單移除。

主分支為 `main`，開發在 `.claude/worktrees/` 的 worktree 與新分支進行。commit 訊息使用 conventional commits，類型用英文、說明用中文，例如 `feat: 新增檔案瀏覽`。

## 指令

如果 `xcode-select` 指向 Command Line Tools，執行前要先指定 Xcode：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

檢查排版、註解語言、檔案組織與模組邊界，結果必須是 `Lint passed.`：

```bash
./scripts/lint.sh
```

自動排版後再檢查：

```bash
./scripts/lint.sh --fix
```

```bash
swift test
```

```bash
swift test --filter WorktreeReaderTests
```

以真實 repo 檢查結果：

```bash
swift run mm-inspect ~/workspace
```

編譯兩個 app（`mm Phone` 需要先在 Xcode 安裝 iOS 平台）：

```bash
xcodebuild -project Apps/mm.xcodeproj -scheme "mm Mac" build
```

```bash
xcodebuild -project Apps/mm.xcodeproj -scheme "mm Phone" -destination "generic/platform=iOS Simulator" build
```

## Review 程式碼

1. 先跑 `./scripts/lint.sh` 與 `swift test`，把失敗項目列入結果。
2. review 只回報問題，不用 `--fix` 改動別人的程式，除非使用者要求修正。
3. 工具檢查不到、需要人工確認的項目：
   - 「不可違反的規則」各項。
   - `docs/architecture.md` 第 5 節的邊界規則，尤其是 View 是否直接連線、`Apps/` 是否藏了邏輯、是否為了跨模組使用而放寬 `public`。
   - 新型別是否屬於第 3 節的某一種角色，名稱是否說得出職責。
   - 函式是否只做一件事、Bool 參數是否有標籤、狀態是否可能不合法。
   - `try?` 與空的 `catch` 是否掩蓋錯誤，`@unchecked Sendable` 是否有說明。
   - 測試是否描述使用者在意的情境，有沒有重複或只測實作細節。
