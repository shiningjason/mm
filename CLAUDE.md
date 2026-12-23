# mm：在 iPhone 上 review 多台 Mac 的 worktree 變更

多台 Mac 各自跑 AI agent，用 iPhone 透過 Tailscale 查看每個 worktree 的變更與原始碼，並記錄 review 進度。Mac 端完全唯讀。

- 設計文件：`docs/superpowers/specs/2026-12-23-mobile-worktree-review-design.md`，行為以此為準
- 實作計畫：`docs/superpowers/plans/`，後續計畫的順序列在 `2026-12-23-git-core.md`

## 語言

- **程式註解一律使用英文**，包含測試、腳本與設定檔。
- 文件（`docs/`、`CLAUDE.md`、README）可使用台灣繁體中文。

## 架構

| 目標 | 職責 |
|---|---|
| `MMCore` | 兩端共用的資料模型、diff 解析、敏感檔名判斷。必須能在 iOS 編譯，不可使用 `Process` |
| `MMGit` | 僅限 macOS。掃描 repo、計算變更與指紋、讀取目錄與檔案 |
| `MMServer` | 僅限 macOS。唯讀 HTTP API、配對、裝置金鑰、決定哪些 worktree 開放 |
| `MMClient` | iPhone app 的邏輯：連線、review 進度、展開狀態。不含畫面，能在 macOS 測試 |
| `Apps/Mac`、`Apps/Phone` | 兩個 app 的畫面，專案為 `Apps/mm.xcodeproj` |
| `mm-inspect` | 開發用命令列工具，以真實 repo 檢查結果 |
| `mm-serve` | 開發用命令列工具，不需要 Mac app 就能啟動伺服器 |

最低版本為 macOS 15 與 iOS 18。

## 指令

如果 `xcode-select` 指向 Command Line Tools，執行前要先指定 Xcode：

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
```

```bash
swift test
```

```bash
swift test --filter WorktreeReaderTests
```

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

GitHub Actions 每次 push 只跑 lint 與測試，不編譯 app，因此修改 `Apps/` 後要在本機編譯。

## 不可違反的規則

1. **不寫入使用者的 repo**，包含 `.git` 內的檔案。需要改 index 時使用暫存副本。
2. **所有 git 指令都經過 `GitRunner`**。它負責停用會執行外部程式的設定、逾時與輸出上限，參數不經過 shell。
3. **讀取檔案都經過 `WorktreeFiles`**。不可直接用手機傳來的路徑開檔。
4. **敏感檔案只提供檔名**，diff 與原始碼都不提供內容。
5. **review 指紋不含行號**，只有位置移動時不可反勾。修改計算方式會讓手機上既有的進度全部失效。
6. 憑證、金鑰與配對碼不可寫入 repo 或紀錄。

## Swift 程式規範

命名與 API 設計依照 [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)，排版與寫法參考 [Google Swift Style Guide](https://google.github.io/swift/)。兩者與下列規則衝突時，以本節為準。

### 自動檢查

用 Xcode 內建的 swift-format，設定在 `.swift-format`。檢查：

```bash
./scripts/lint.sh
```

自動排版後再檢查：

```bash
./scripts/lint.sh --fix
```

**以下時機一定要跑，結果必須是 `Lint passed.`：**

- **review 程式碼時**：先跑 `./scripts/lint.sh` 與 `swift test`，把失敗項目列入 review 結果，再開始人工檢查。review 只回報問題，不要用 `--fix` 改動別人的程式碼，除非使用者要求修正。
- **每次 commit 前**。

不可為了通過檢查而放寬 `.swift-format` 或加上 `// swift-format-ignore`，除非使用者同意。

工具會檢查排版、行長、import 順序、大小寫命名、底線開頭、強制解包、`try!`、提早離開，以及註解是否含中文。**工具檢查不到、review 時要人工確認的有**：命名是否清楚、存取權限是否最小、`try?` 是否掩蓋錯誤、`@unchecked Sendable` 是否合理、註解是否說明原因，以及「不可違反的規則」各項。

### 命名

- 型別與 protocol 用 `UpperCamelCase`，其餘一律 `lowerCamelCase`，常數與 enum case 也是。
- 縮寫依位置統一大小寫：`repoID`、`urlString`、`HTTPServer`。
- 以呼叫端讀起來清楚為準，清楚比簡短重要。不用非通用縮寫，也不重複型別資訊：用 `remove(path)`，不用 `removePathString(path)`。
- 依用途命名，不依型別：用 `worktree: URL`，不用 `url: URL`，除非用途已很明確。
- 沒有副作用的方法用名詞（`snapshot(of:)`），有副作用的用動詞（`revoke(_:)`）。
- Bool 讀起來像敘述：`isBinary`、`hasChanges`。
- 建立物件的工廠方法以 `make` 開頭。
- 描述能力的 protocol 用 `-able`、`-ible` 或 `-ing` 結尾，描述事物的用名詞。
- 不用底線開頭表示私有，用 `private`。

### 排版

- 縮排 4 個空格，每行以 100 字元為目標，上限 120。
- 左大括號不換行。多行的陣列與字典，最後一項也加逗號。
- 一個檔案一個主要型別，檔名與型別相同。擴充既有型別的檔案命名為 `型別+功能.swift`。
- `import` 依字母排序，只引入實際用到的模組。

### 寫法

- 預設用 `struct` 與 `let`。需要共用可變狀態時用 `actor`，有明確理由才用 `class`，並標為 `final`。
- 存取權限取最小：預設 `internal`，能用 `private` 就用，跨模組才用 `public`。
- 用 `guard` 提早離開，避免多層巢狀。
- 不用 `!` 強制解包、`try!`、`as!`。測試改用 `#require`。
- 不用 `try?` 掩蓋錯誤，除非失敗確實可以忽略。
- 錯誤用具體的 `enum: Error` 表示。

### 並行

- 維持 Swift 6 語言模式，不得有資料競爭警告。
- 用 `async`／`await` 與 `actor`。會阻塞的工作不可直接放在 async 函式中執行，參考 `GitRunner` 的做法。
- 不用 `@unchecked Sendable` 與 `nonisolated(unsafe)`。無法避免時，註解說明為何安全。

### 註解

- 說明「為什麼」，不重述程式碼在做什麼。
- 從宣告看不出用途或限制的 `public` API，用 `///` 寫一句英文摘要。

## 測試

**以重點情境的行為測試與 smoke test 為主，不替每個函式寫單元測試。**

- 從使用者的角度寫：「撤銷的手機立刻無法存取」，而不是「`revoke` 會移除陣列元素」。測試名稱就是情境。
- 從最外層的介面測試：Mac 端打 API，git 相關使用 `TestRepo` 建立的真實暫存 repo。不使用 mock，也不測 private 或內部元件。
- 每個功能先寫一條走完主要流程的 smoke test，再針對出錯代價高的情境補測試：安全、資料遺失、review 進度錯誤。
- 只有輸入變化多、從外層難以涵蓋的邏輯才單獨測試，例如 diff 解析。
- 新增測試前先問：這項壞掉時使用者會發現什麼？答不出來就不寫。同一情境已經涵蓋的也不重複寫。
- **所有測試加起來要在一分鐘內跑完**，包含之後的 iPhone app，不含首次下載與編譯套件。接近上限時，先合併或刪除價值低的測試，不要放寬這個上限。
- 測試要能平行執行，互不共用狀態。不用 `sleep` 等待，與時間有關的行為注入時鐘。需要模擬器或實機的測試只留少數 smoke test。
- 不追求覆蓋率數字。review 時，重複或只測實作細節的測試也要指出來。
- 新功能先寫會失敗的情境測試，再實作。

## 開發慣例

- commit 前 `./scripts/lint.sh` 與 `swift test` 必須全部通過。
- 主分支為 `main`，開發在 `.claude/worktrees/` 的 worktree 與新分支進行。
- commit 訊息使用 conventional commits。
