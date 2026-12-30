# mm 程式寫作規範

目標是讓人打開任何一個檔案，都能在一分鐘內知道它負責什麼、依賴誰、從哪裡讀起。模組邊界另見 `docs/architecture.md`。

## 依據

依序採用以下公開規範，前面的優先。本文件只寫出 mm 做了選擇、或這些規範沒有規定的部分。

1. [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/)：命名與 API 設計。
2. [Google Swift Style Guide](https://google.github.io/swift/)：檔案組織、排版、寫法。
3. [Airbnb Swift Style Guide](https://github.com/airbnb/swift)：Google 沒有規定的細節，以及 SwiftUI。
4. [SwiftLint](https://realm.github.io/SwiftLint/rule-directory.html) 的預設門檻：檔案、型別、函式的大小上限。
5. 《Clean Code》與《Software Engineering at Google》：函式設計與測試。

現有程式與本文件不一致時，以本文件為準，不要模仿現有寫法。

## 1. 檔案

### 一個檔案放什麼

**每個檔案只有一個對外可見的頂層型別，檔名與它相同。**「對外可見」指沒有標 `private` 或 `fileprivate`。

可以和主要型別放在同一個檔案的只有三種：

1. **巢狀型別**。只在主要型別的語境下才有意義的型別，寫在它裡面：`DiffLine.Kind`、`PhoneModel.Connection`。
2. **`private` 的輔助型別**。只有這個檔案用到，例如 View 的私有子畫面、解碼用的中介結構。
3. **主要型別自己的 `extension`**，包含 protocol conformance。

其他情況一律開新檔案。判斷方式：

| 情況 | 做法 |
|---|---|
| 兩個型別誰也不屬於誰（`FileChange` 與 `WorktreeSummary`） | 各自一個檔案 |
| B 只是 A 的一部分，離開 A 沒有意義（`DiffLine` 的 `Kind`） | B 巢狀在 A 裡面 |
| B 只有這個檔案用到 | B 標 `private`，留在同一個檔案 |
| `private` 的輔助型別後來被第二個檔案用到 | 拿掉 `private`，搬到自己的檔案 |
| 擴充別的模組或別的檔案的型別（`extension View`） | 新檔案，命名為 `型別+功能.swift`，例如 `View+RefreshOnOpen.swift` |

不建立雜物檔：`Models.swift`、`Types.swift`、`Utils.swift`、`Helpers.swift`、`Extensions.swift`、`Constants.swift`、`Common.swift`。常數放在使用它的型別裡。

> 為什麼不是「相關的小型別可以放一起」：Google 的規範允許這個例外，Swift 社群也普遍反對僵硬的一型別一檔。但「相關」沒有客觀標準，檔案會慢慢變成雜物檔，而且從檔名找不到型別。這裡改用巢狀與 `private` 表達「相關」，同樣能把緊密的型別放在一起，判斷標準卻是明確的。

### 大小上限

| 對象 | 目標 | 上限 | 超過時 |
|---|---|---|---|
| 檔案 | 200 行 | 400 行（腳本檢查） | 把一組相關的方法抽成新型別，或把 `private` 子畫面搬出去 |
| 型別本體 | 150 行 | 250 行 | 代表它有第二個職責，拆開 |
| 函式本體 | 20 行 | 50 行 | 抽出有名字的步驟 |
| 參數 | 3 個 | 5 個 | 把一起出現的參數包成一個型別 |
| 巢狀深度 | 2 層 | 3 層 | 用 `guard` 提早離開，或抽出函式 |
| 每行 | 100 字元 | 120 字元 | 換行 |

上限來自 SwiftLint 的預設值。不要為了壓行數而把程式擠在同一行或刪除空行。

### 型別內的順序

```swift
/// One sentence on what this type is responsible for.
public struct Example {
    // 1. Nested types
    // 2. Static constants
    // 3. Stored properties: public first, private last
    // 4. Initializers
    // 5. Computed properties
    // 6. Methods, grouped by topic with `// MARK: - Topic`
    // 7. Private helpers, directly below the group that uses them or in a last group
}

// MARK: - CustomStringConvertible

extension Example: CustomStringConvertible { ... }
```

- 超過 80 行的型別用 `// MARK: - 主題` 分段。分段依主題，不依存取權限。
- 新方法放進所屬的分段，不要習慣性加在檔案最後。
- protocol conformance 寫在同一個檔案的 `extension`，一個 protocol 一個 `extension`。編譯器自動產生的（`Codable`、`Equatable`、`Sendable`）直接寫在宣告上。
- `import` 依字母排序，只引入實際用到的模組。

## 2. 命名

依 Swift API Design Guidelines。最常用到的幾條：

- 型別與 protocol 用 `UpperCamelCase`，其餘用 `lowerCamelCase`。縮寫依位置統一大小寫：`repoID`、`urlString`、`HTTPServer`。
- **以呼叫端讀起來像一句英文為準**，清楚比簡短重要：`ledger.state(of: file, in: worktree)`。
- 依用途命名，不依型別：`worktree: URL`，不用 `url: URL`。
- 沒有副作用的用名詞（`snapshot(of:)`），有副作用的用動詞（`revoke(_:)`）。會修改自己的用動詞原形，回傳新值的用過去分詞或名詞（`sort()`、`sorted()`）。
- Bool 讀起來是敘述：`isBinary`、`hasChanges`。
- **Bool 參數一定要有標籤**，或拆成兩個方法。呼叫端不可出現看不出意義的 `true`：

  ```swift
  review.setExpanded(true, file)          // Bad: what is true?
  review.setExpanded(file, to: true)      // Good
  review.expand(file)                     // Better, if both directions have a clear verb
  ```

- 同一個概念全專案只用一個詞。`worktree`、`repo`、`review`、`fingerprint`、`pairing`、`device` 的意思以設計文件為準，不另外發明同義詞。
- 工廠方法以 `make` 開頭。描述能力的 protocol 用 `-able`、`-ing`，描述事物的用名詞。
- 不用非通用縮寫（`cfg`、`mgr`、`ctx`），不用底線開頭表示私有。
- 不用 `Manager`、`Helper`、`Util`、`Data`、`Info` 這類不帶資訊的字。

## 3. 函式

- **一個函式只做一件事，而且在同一個抽象層次**。讀起來應該像一串步驟的名稱，細節在被呼叫的函式裡。
- **查詢與修改分開**：回傳值的函式不改變狀態，改變狀態的函式不回傳查詢結果。
- 用 `guard` 處理不成立的情況並提早離開，正常流程留在最外層、不縮排。
- 不用旗標參數切換兩種行為，改成兩個函式。
- 回傳兩個以上相關的值時定義一個有名字的型別。`public` 的 API 不回傳 tuple。
- 不留註解掉的程式、沒被呼叫的程式、「以後可能會用到」的參數。
- 同樣的邏輯出現第三次才抽出共用。兩次相似但目的不同的程式不必合併。

## 4. 型別與狀態

- 預設用 `struct` 與 `let`。需要共用可變狀態時用 `actor`。只有畫面狀態（`@Observable`）或必須是參考型別時才用 `class`，並標為 `final`。
- **讓不合法的狀態無法表示**。互斥的狀態用帶關聯值的 `enum`，不用多個 Optional 或 Bool 拼湊：

  ```swift
  // Bad: four combinations, two are meaningless
  var isLoading: Bool
  var error: ClientError?

  // Good
  enum Connection { case loading, online, failed(ClientError) }
  ```

- 同一份資料只存一個地方，衍生的值用計算屬性。
- 存取權限取最小：能用 `private` 就用，其次 `internal`，跨模組才用 `public`。可變屬性對外用 `private(set)`。
- 不用 `!` 強制解包、`try!`、`as!`。測試用 `#require`。
- 魔術數字給名字，放在使用它的型別裡：`private static let maxPairRequestSize = 4096`。

## 5. 錯誤處理

- 每個模組用具體的 `enum: Error` 表示自己會發生的失敗，case 依「呼叫端能做什麼」區分，不依發生的位置。
- 錯誤往上丟，直到有能力處理的那一層：轉接層丟出，model 決定狀態，`Apps/` 決定文案。
- 不用 `try?` 丟掉錯誤，除非失敗確實不影響結果，並用註解說明原因。空的 `catch` 同樣要註解。
- 不用 Optional 或空集合代表失敗。「沒有資料」與「讀取失敗」是不同的結果。
- 錯誤訊息與紀錄不可包含憑證、金鑰、配對碼、磁碟上的完整路徑。

## 6. 並行

- 維持 Swift 6 語言模式，不可有資料競爭的警告。
- 用 `async`／`await` 與結構化並行（`async let`、`TaskGroup`）。只有工作必須比呼叫它的畫面活得久時才建立 `Task { }`，並用註解說明。
- 會阻塞的工作（等待行程、大量檔案 I/O）不可直接放在 `async` 函式裡執行。
- 不用 `@unchecked Sendable`、`nonisolated(unsafe)`、`DispatchQueue`、lock。無法避免時用註解說明為什麼安全。
- `actor` 的方法在每個 `await` 之後都要假設狀態已經被別人改過。

## 7. SwiftUI

- 一個畫面一個檔案。只有這個畫面用到的子畫面寫成 `private struct` 留在同一個檔案，被第二個畫面用到就搬出去。
- `body` 超過 40 行或巢狀超過 3 層時，把一塊抽成子畫面（`struct`），不要抽成回傳 `some View` 的方法或計算屬性，子畫面才能獨立更新。
- View 的屬性順序：傳入的值、`@Environment`、`@State`、`body`、私有方法。`@State` 一律 `private`。
- `@State` 只放純畫面的狀態。業務狀態放在 `…Model`，由上層傳入。
- View 內不寫業務規則，不做格式以外的計算，不直接連線或讀寫檔案。
- 使用者看得到的文字用台灣繁體中文，只寫在 `Apps/`。
- 每個可以點的圖示都有 `accessibilityLabel`，點擊範圍至少 44 x 44 點。

## 8. 註解

- 程式說明「做什麼」，註解只說明「為什麼」：限制、取捨、不明顯的後果。能靠改名字說清楚的就改名字。
- 每個 `public` 型別，以及從宣告看不出用途或限制的 `public` 成員，用 `///` 寫一句摘要。
- 不寫重述程式的註解、作者與日期、分隔線、TODO。待辦事項開 issue。
- 註解與程式一起更新。過時的註解比沒有註解更糟。

## 9. 測試

依《Software Engineering at Google》的原則：測行為，不測實作；透過公開介面測；用真實的實作，不用 mock。

- **一個測試描述一個使用者在意的情境**，名稱就是情境：`revokedPhoneLosesAccessAtOnce`。不替每個函式各寫一個測試。
- 從最外層的公開介面測：Mac 端打 HTTP API，git 使用 `TestRepo` 建立的真實暫存 repo，iPhone 端操作 `…Model`。
- 外部世界用記憶體內的假實作替換（儲存、網路傳輸、時鐘），不用 mock 框架，不驗證「某個方法被呼叫了幾次」。
- 只有輸入組合多、從外層難以涵蓋的純邏輯才單獨測試，例如 diff 解析。只有這種測試可以用 `@testable import`。
- 每個功能先寫一條走完主要流程的測試，再補出錯代價高的情境：安全、資料遺失、review 進度錯誤。
- 新增測試前先問：這項壞掉時使用者會發現什麼？答不出來就不寫。
- 新功能先寫會失敗的情境測試，再實作。修 bug 先寫能重現的測試。
- 測試互不共用狀態，可以平行執行。不用 `sleep`，與時間有關的行為使用傳入的時鐘。
- **全部測試在一分鐘內跑完**，不含首次下載與編譯套件。接近上限時先合併或刪除價值低的測試。
- 測試程式同樣遵守本文件，但測試的輔助型別可以和測試放在同一個檔案。
