# mm 架構

這份文件定義 mm 的模組邊界。新增或修改程式前先讀「新程式碼放哪裡」，找不到合適位置時先停下來問，不要自行新增模組或放寬邊界。

產品行為以 `docs/superpowers/specs/2026-12-23-mobile-worktree-review-design.md` 為準，這份文件只規定程式怎麼分層。

## 1. 原則

這些原則來自業界通用做法，不是從現有程式歸納出來的。

| # | 原則 | 在 mm 的意思 | 出處 |
|---|---|---|---|
| P1 | 相依方向只能往內 | 畫面依賴邏輯，邏輯依賴資料模型，反過來不行。資料模型不知道 HTTP、git、SwiftUI 的存在 | Clean Architecture 的 Dependency Rule |
| P2 | 外部世界都經過轉接層 | 行程、檔案、鑰匙圈、網路、時間各只有一個型別可以碰，其他程式只呼叫那個型別 | Ports and Adapters（Hexagonal） |
| P3 | 核心是純函式，副作用留在邊緣 | 解析、比對、計算進度都是「輸入值、輸出值」，不讀檔、不連線，因此不用 mock 就能測 | Functional Core, Imperative Shell |
| P4 | 畫面是狀態的函式，資料單向流動 | View 讀取 model 的狀態、呼叫 model 的方法，不自己保存業務狀態，也不自己連線 | Apple 的 SwiftUI 資料流與 Observation |
| P5 | 邊界交給編譯器與腳本檢查 | 模組邊界用 Swift package target 與 `public` 表達，`scripts/check_structure.py` 檢查 import | Modular architecture with SwiftPM |
| P6 | 物件在最外層組裝 | 只有 app 進入點與命令列工具的 `main.swift` 決定用哪個實作，其他型別由 `init` 參數取得相依物件 | Composition Root、Dependency Injection |
| P7 | 兩端之間只有一份契約 | Mac 與 iPhone 只透過 `MMCore` 定義的格式溝通，格式有版本 | Contract-first API |

## 2. 模組與相依方向

```
        iPhone                                   Mac
┌──────────────────┐                  ┌──────────────────┐
│   Apps/Phone     │  畫面            │    Apps/Mac      │
└────────┬─────────┘                  └────────┬─────────┘
         ▼                                     ▼
┌──────────────────┐                  ┌──────────────────┐
│    MMClient      │  畫面狀態與邏輯  │     MMHost       │
└────────┬─────────┘                  └────────┬─────────┘
         │                                     ▼
         │                            ┌──────────────────┐
         │                            │    MMServer      │  HTTP API、配對、開放範圍
         │                            └────┬────────┬────┘
         │                                 │        ▼
         │                                 │  ┌───────────┐
         │                                 │  │   MMGit   │  讀取 git
         │                                 │  └─────┬─────┘
         ▼                                 ▼        ▼
┌─────────────────────────────────────────────────────────┐
│                         MMCore                          │  兩端的契約
└─────────────────────────────────────────────────────────┘
```

箭頭是「可以 import」。沒有畫出來的方向都不允許，尤其是：

- `MMClient` 與 `Apps/Phone` 不可 import `MMGit`、`MMServer`、`MMHost`。
- `MMGit` 不知道 HTTP，`MMCore` 不知道任何其他模組。
- `Apps/` 只 import 自己正下方的那一個模組與 `MMCore`。`Apps/Mac` 不直接使用 `MMServer`、`MMGit`、`Hummingbird`。

| 模組 | 職責 | 可以 import | 平台 |
|---|---|---|---|
| `MMCore` | 兩端共用的契約：API 的請求與回應、資料模型、兩端都要用到的純函式 | `Foundation` | iOS、macOS |
| `MMGit` | 唯讀地讀取 git 與 worktree 的檔案，計算變更與指紋 | `Foundation`、`CryptoKit`、`MMCore` | macOS |
| `MMServer` | HTTP API、配對、裝置金鑰、決定哪些 worktree 開放 | `Foundation`、`CryptoKit`、`MMCore`、`MMGit`、`Hummingbird`、`HTTPTypes`、`Logging` | macOS |
| `MMHost` | Mac app 的邏輯：啟動伺服器、掃描與設定、配對流程、每個畫面的狀態。沒有畫面 | `Foundation`、`Observation`、`MMCore`、`MMServer` | macOS |
| `MMClient` | iPhone 的邏輯：連線、保存、review 進度、每個畫面的狀態。沒有畫面 | `Foundation`、`Observation`、`Security`、`MMCore` | iOS，可在 macOS 測試 |
| `Apps/Phone` | iPhone 的畫面、文案、只有 iOS 才有的系統功能 | `SwiftUI`、`UIKit`、`LocalAuthentication`、`Observation`、`Foundation`、`MMClient`、`MMCore` | iOS |
| `Apps/Mac` | Mac 的畫面、文案、只有 macOS 才有的系統功能 | `SwiftUI`、`AppKit`、`CoreImage`、`ServiceManagement`、`Observation`、`Foundation`、`MMHost`、`MMCore` | macOS |
| `mm-inspect`、`mm-serve` | 開發用命令列工具，只做組裝 | package 內的模組 | macOS |

要 import 表上沒有的模組或套件，等於修改架構，必須先取得使用者同意，並同時更新這張表與 `scripts/check_structure.py`。

## 3. 每個型別都屬於一種角色

新增型別前先決定它是哪一種角色。一個型別只能是一種，如果同時像兩種，就拆成兩個。

| 角色 | 做什麼 | 寫法 | 命名 | 可以放在 |
|---|---|---|---|---|
| 資料模型 | 描述一件事物的值 | `struct` 或 `enum`，`Sendable`、`Equatable`，沒有副作用 | 名詞：`FileChange` | 任何模組 |
| API 訊息 | 一次請求或回應的格式 | `struct`，`Codable` | `…Request`、`…Response` | 只在 `MMCore` |
| 純邏輯 | 解析、轉換、計算 | 沒有儲存狀態的 `enum` 命名空間，或值型別上的方法 | `…Parser`、`…Resolver`，或名詞 | 任何邏輯模組 |
| 轉接層 | 唯一可以碰某個外部資源的地方 | 無狀態用 `struct`，有共用狀態用 `actor` | `…Runner`、`…Reader`、`…Client`、`…Store` | `MMGit`、`MMServer`、`MMClient` |
| 畫面狀態 | 一個畫面或整個 app 的狀態與操作 | `@MainActor @Observable final class` | `…Model` | `MMClient`、`MMHost` |
| 畫面 | 把狀態畫出來 | SwiftUI `View`，`struct` | `…View`、`…Row`、`…Button` | 只在 `Apps/` |
| 組裝 | 建立物件並接在一起 | `@main` 的 `App`、`main.swift` | `…App` | 只在 `Apps/` 與命令列工具 |

不建立這些角色以外的型別。特別是不使用 `Manager`、`Helper`、`Util`、`Service`、`Handler` 這類看不出職責的名稱，遇到時代表職責還沒想清楚。

## 4. 資料流

### iPhone

```
View ──呼叫方法──▶ Model ──▶ APIClient ──HTTPS──▶ Mac
  ▲                  │  └──▶ PhoneStorage（檔案、鑰匙圈）
  └────讀取狀態──────┘
```

兩個 app 都遵守以下規則，Mac 的 View 對應的是 `MMHost` 的 model。

1. View 只做三件事：讀取 model 的屬性、呼叫 model 的方法、保存純畫面的狀態（捲動位置、是否顯示 sheet）。
2. View 不建立也不持有 `APIClient`、`PhoneStorage`，不解析資料，不決定錯誤要不要重試。
3. Model 是狀態唯一的來源。同一份資料不在兩個地方各存一份，衍生的值用計算屬性。
4. Model 的狀態只能由自己的方法修改，對外的屬性用 `private(set)`。
5. 轉接層不知道 model 的存在，只回傳值或丟出錯誤。

### Mac

```
HTTP 請求 ─▶ Middleware ─▶ 路由 ─▶ WorktreeLibrary ─▶ MMGit 的讀取型別 ─▶ GitRunner ─▶ git
            （驗證、錯誤）        （開放範圍、快取）
```

1. 路由只做三件事：取出參數、呼叫一個方法、把結果轉成回應。路由內不執行 git、不開檔、不寫商業規則。
2. 手機傳來的 ID 與路徑一律視為不可信，只有 `WorktreeLibrary` 可以把 ID 換成磁碟上的位置，只有 `WorktreeFiles` 可以把路徑換成檔案。
3. 所有 git 指令經過 `GitRunner`，所有外部行程經過 `CommandRunner`。其他地方不可使用 `Process`。
4. 錯誤轉成 HTTP 回應只在一個地方做，回應不可帶出磁碟路徑或 git 的訊息。

## 5. 邊界規則

以下每一條都能在 review 時明確判斷是否違反。標示「腳本」的由 `./scripts/lint.sh` 檢查。

1. **import 依照第 2 節的表**（腳本）。
2. **跨模組只能使用 `public` 的型別與方法**。不可為了讓另一個模組使用而把內部細節改成 `public`，應該先想清楚要公開的是哪個操作。
3. **使用者看得到的文字只出現在 `Apps/`**。`Sources/` 內的型別丟出型別化的錯誤，由 `Apps/` 轉成文案。`Sources/` 內不可出現中文（腳本）。
4. **`MMCore` 只放兩端都會用到的東西**。只有一端使用的型別放回那一端的模組。
5. **`MMCore` 沒有副作用**：不讀寫檔案、不連線、不讀取現在時間、不使用 `Process`。
6. **`MMClient` 與 `Sources/` 內的其他模組不 import `SwiftUI`、`UIKit`、`AppKit`**（腳本）。
7. **`Apps/` 內不放需要測試的邏輯**。判斷方式：如果這段程式有分支、迴圈或錯誤處理，而且壞掉時使用者會發現，它就屬於 `Sources/`。
8. **相依物件由 `init` 傳入，並提供正式環境的預設值**。不使用 singleton、全域可變狀態、service locator。
9. **只在碰到外部世界、而且測試需要替換時才定義 protocol**。不為每個型別配一個 protocol，也不為了「以後可能會換」預先抽象。
10. **時間由外部傳入**。到期、時間戳記這類會影響行為的時間，由 `init` 傳入的時鐘提供，不在內部直接呼叫 `Date()`，測試才不需要等待。單純計算逾時不在此限。
11. **共用的可變狀態只存在於 `actor` 或 `@MainActor` 的 model**。其他型別都是不可變的值或無狀態的轉接層。

## 6. 新程式碼放哪裡

| 我要加的東西 | 放在 |
|---|---|
| API 新增欄位或端點的格式 | `MMCore`，並依第 7 節處理版本 |
| 一個新的 git 查詢 | `MMGit`，經過 `GitRunner` |
| 讀取 worktree 內的檔案或目錄 | `MMGit` 的 `WorktreeFiles` |
| 新的 HTTP 端點 | `MMServer` 的路由，實際工作放在 `WorktreeLibrary` 或對應的 store |
| 驗證、權限、開放範圍 | `MMServer` |
| iPhone 呼叫新的端點 | `MMClient` 的 `APIClient` 加一個方法 |
| iPhone 上要保存的資料 | `MMClient`，經過 `PhoneStorage` |
| iPhone 某個畫面的狀態與操作 | `MMClient` 的 `…Model` |
| Mac 某個畫面的狀態與操作、啟動伺服器、設定的讀寫流程 | `MMHost` 的 `…Model` |
| iPhone 上的計算（排序、分組、進度、語法上色） | `MMClient` 的純邏輯型別 |
| 畫面、版面、動畫、文案、圖示 | `Apps/Phone` 或 `Apps/Mac` |
| 只有單一平台才有的系統功能（Face ID、登入時開啟、QR code） | 對應的 `Apps/`，包成一個小型別，不混進 View |
| 測試用的假資料與輔助工具 | `Tests/MMTestSupport` |

模組內的檔案超過 12 個時，依功能分成子目錄（例如 `Pairing/`、`Review/`），不依種類分（不要 `Models/`、`Utils/`、`Extensions/`）。同一個功能的模型、邏輯與轉接層放在一起。

## 7. API 契約

1. `MMCore` 的 `Codable` 型別就是線上格式。修改它們等於修改 API。
2. 相容的修改：新增選填欄位、新增端點。舊版 app 必須仍能解碼。
3. 不相容的修改：移除或改名欄位、改變欄位意義、把選填改成必填、新增舊版無法處理的 enum case。這類修改要增加 `API.version`，並確認兩端對版本不符都有明確的錯誤。
4. review 指紋的計算方式屬於契約。修改會讓手機上既有的進度失效，必須先取得使用者同意。
5. 端點清單與錯誤代碼以設計文件第 8、9 節為準，修改 API 時同步更新。

## 8. 現有程式尚未符合的地方

這份規範寫在功能程式合併之前。用它檢驗功能分支後找到的問題列在 `docs/compliance-backlog.md`，功能程式合併前要依那份清單修正。清單清空後刪除該檔案與這一節。
