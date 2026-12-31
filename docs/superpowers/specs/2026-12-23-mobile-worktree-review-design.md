# mm：在 iPhone 上 review 多台 Mac 的 worktree 變更

- 日期：2026-12-23
- 狀態：設計已口頭確認，待書面審閱
- `mm` 為暫定名稱

## 1. 目標

多台 Mac 各自跑不同的 AI agent。agent 改完程式後，用 iPhone 就能看每台 Mac、每個 repo、每個 worktree 的變更，也能瀏覽原始碼與目錄結構，並記錄 review 進度。

### 成功標準

1. 首頁一次看到所有已配對 Mac 的 worktree，任何一台離線都不影響其他台。
2. 不管 agent 有沒有 commit、用的是哪一家 agent，變更都看得到。
3. 勾選過的檔案再被修改時，一定會自動反勾。
4. 手機無法修改 Mac 上的任何 repo，也讀不到開放範圍以外的內容。

### 第一版不做

評論、把意見送回 agent、寫入或 git 操作、終端機、推播、搜尋、iPad 專用版面、逐 commit 檢視、跨裝置同步 review 進度、Mac 以外的主機。

## 2. 架構

```
iPhone app ──HTTPS（tailnet 內）──> Tailscale Serve ──> 127.0.0.1 ──> Mac app ──> git
     └── 每台 Mac 各自直連，沒有中央伺服器
```

| 單元 | 職責 | 依賴 |
|---|---|---|
| `MMCore`（共用 package） | API 資料格式與 diff 模型 | 無 |
| `MMGit`（Mac） | 找出 repo／worktree、計算與解析 diff、讀檔、路徑檢查 | `MMCore`、系統的 `git` |
| `MMServer`（Mac） | HTTP API、配對、驗證 | `MMCore`、`MMGit` |
| `MMHost`（Mac） | 啟動伺服器、設定、配對流程，不含畫面 | `MMCore`、`MMServer` |
| `MMClient`（iPhone） | 連線、review 進度、展開狀態，不含畫面 | `MMCore` |
| Mac app | 選單列介面：開放目錄、配對、裝置管理 | `MMHost` |
| iPhone app | 首頁、變更、檔案、設定的畫面 | `MMClient` |

全部使用 Swift 與 SwiftUI。最低版本為 macOS 15 與 iOS 18。

Mac 端採用一般 app 而非 launchd 背景程式，因為 repo 多在 `~/Documents`，需要由 app 向使用者取得檔案權限。Mac app 不使用 App Sandbox，否則無法對各目錄執行 `git`。

## 3. 開放範圍

- 用系統的資料夾視窗多選「工作目錄」，存成清單。
- 往下掃描 git 專案，找到後不再深入該專案，並略過隱藏目錄與 `node_modules` 等相依套件目錄。隱藏目錄本身仍可直接選為工作目錄。因此 repo 內另外巢狀的獨立 repo 與 submodule 不會單獨列出。
- 之後新增的專案會自動出現，可個別排除。Mac app 會列出目前開放的所有專案。
- 掃描不跟隨 symlink。例如 `~/Documents/app` 指向 `~/workspace/app`，要看它必須另外加入 `~/workspace`。
- 主 repo 在開放目錄內時，以 `git worktree list` 列出它的所有 worktree，包含位於目錄外的。
- 開放目錄內只有 worktree、主 repo 在目錄外時，只開放該 worktree，不連帶開放主 repo 或其他 worktree。
- 不屬於任何 git 專案的檔案不提供。

## 4. 變更的計算

比較「基準點」與「工作目錄現況」，涵蓋已 commit、已 stage、未 stage 與未追蹤的新檔案。

### 基準點

1. repo 有手動指定主分支時，使用該分支。
2. 否則候選為 `origin/HEAD` 指向的分支，以及本機的 `main`、`master`，並排除目前所在的分支。沒有 `origin/HEAD` 時（自行 `git remote add` 的 repo 常見），改用 `origin/main` 與 `origin/master`。
3. 對每個候選計算與 `HEAD` 的 merge-base，選離 `HEAD` 最近的一個。
4. 沒有候選時以 `HEAD` 為基準，只顯示未 commit 的變更。repo 尚無任何 commit 時，以空目錄為基準。

因此在 `main` 上工作時，會顯示尚未 push 與未 commit 的變更。app 不執行 `git fetch`，`origin` 以本機現有資料為準。畫面會標示目前使用的基準分支。

### 顯示規則

- 支援新增、修改、刪除、重新命名。
- 二進位檔只顯示檔名與狀態。
- 單檔 diff 超過 2,000 行時先收合，點開才載入。原始碼檢視上限為 2 MB。
- 首頁依最近變更時間排序，取最後 commit 時間與變更檔案修改時間中較新者。

### 執行 git

- 參數以陣列傳遞，不經過 shell。
- 設定 `GIT_OPTIONAL_LOCKS=0`，避免檢視時寫入 index 或干擾 agent。
- 使用 `--no-ext-diff`、`--no-textconv` 並停用 `core.fsmonitor` 與 git hooks，不執行 repo 指定的這幾類外部程式。
- 每個指令都有逾時與輸出上限，並限制同時執行數量。

## 5. Review 進度

### 指紋

每個變更檔案由 Mac 計算一個指紋，隨同一次讀取的 diff 一起回傳。

- 文字檔：涵蓋狀態、新舊路徑、檔案模式與所有 diff 行，但不含行號。只有位置移動時不會反勾。
- 二進位檔：涵蓋狀態、新舊路徑、檔案模式與新舊內容的雜湊值。
- 無法讀取的檔案：涵蓋狀態、新舊路徑、檔案模式、大小與修改時間，因為無法得知內容。
- 以每台 Mac 自己的隨機金鑰做 HMAC-SHA256，避免從指紋猜出敏感檔案的內容。

### 狀態

| 狀態 | 條件 |
|---|---|
| 未 review | 沒有紀錄 |
| 已 review | 紀錄的指紋與目前相同 |
| review 後又有變更 | 指紋不同 |

- 勾選時記錄的是**畫面上那一版**的指紋。閱讀期間檔案又被修改時，更新後會顯示為已變更。
- 一旦進入「review 後又有變更」就維持該狀態，直到重新勾選。即使內容改回原樣也不自動恢復。
- 檔案從變更清單消失後刪除紀錄，之後再出現視為未 review。只有成功取得完整清單時才更新或刪除，連線失敗不影響紀錄。
- 目錄狀態由底下的變更檔案推算：全部完成、部分完成、未完成。目錄本身不存狀態，因此新檔案出現時會自動不再算完成。
- 切換目錄時，若尚未全部完成就全部勾選，已全部完成則全部取消。

### 顯示

- 首頁與 worktree 頁顯示「已 review 數 / 變更檔案總數」，worktree 頁另有進度條。
- 檔案與目錄可個別展開或收合，另有「全部展開」與「收合已 review」。
- 勾選後自動收合，反勾後自動展開。

### 儲存

只存在 iPhone，以 Mac、worktree、檔案路徑為鍵，內容為指紋與狀態，不含程式碼。換手機或刪除 app 後會重新開始。

## 6. iPhone 畫面

1. **首頁**：所有 Mac 的 worktree 合併列出，顯示 Mac、repo、分支、增減行數與進度。離線的 Mac 另外標示。
2. **變更**：依目錄分組的單欄 diff，有語法顏色，可跳到上、下一個檔案。
3. **檔案**：目錄樹與原始碼，有語法顏色與行號。
4. **設定**：新增與移除 Mac、Face ID 鎖。

採手動下拉更新，進入首頁與變更畫面、從背景回到 app 時也會更新一次。

## 7. 安全

### 連線

- API 只監聽 `127.0.0.1`，由 Tailscale Serve 提供 tailnet 內的 HTTPS。
- 不使用 Tailscale Funnel。未帶 Tailscale 使用者身分標頭的請求一律拒絕，作為誤開 Funnel 時的額外防線。這個標頭不能取代裝置驗證，因為 Mac 本機的程式可以偽造它。
- Mac app 檢查 Serve 是否就緒，未設定時顯示需要執行的指令，由使用者自行執行。

### 配對

1. Mac 產生一次性配對碼，QR code 內含 HTTPS 位址與配對碼。
2. 配對碼兩分鐘後失效，使用一次即作廢，並限制嘗試次數。
3. 配對成功後發給該裝置一組 256-bit 隨機金鑰，之後每個請求都要附上。
4. iPhone 將金鑰存在 Keychain，且不隨備份轉移。Mac 只存金鑰的 SHA-256。
5. Mac app 可逐台撤銷，立即生效。

### 讀取限制

- API 只有讀取功能，唯一會改變 Mac 狀態的端點是配對，且只影響裝置清單。
- repo 與 worktree 以不透明 ID 指定，不接受絕對路徑。
- 檔案以相對路徑指定，解析 symlink 後必須仍在該 worktree 內，且不可位於 `.git`。
- 只提供已追蹤，或未追蹤但未被忽略的檔案。symlink 的目標也適用同一規則。
- `.env`、`.env.*`、`.netrc`、`*.pem`、`*.key`、`*.p12`、`*.pfx`、`id_rsa`、`id_ed25519` 等只顯示檔名，diff 與原始碼都不提供內容。`.env.example`、`.env.sample`、`.env.template` 除外。重新命名時，新舊路徑任一符合即隱藏。

### 手機與紀錄

- 可開啟 Face ID 鎖，開啟與關閉都要先驗證身分。鎖定時不能配對或移除 Mac。程式碼只放在記憶體，不寫入磁碟快取。
- 切到背景時遮住畫面，避免程式碼出現在 app 切換畫面。
- Mac 端紀錄不含程式碼、金鑰或配對碼。

## 8. API

| 方法 | 路徑 | 用途 |
|---|---|---|
| POST | `/v1/pair` | 以配對碼換取裝置金鑰 |
| GET | `/v1/worktrees` | worktree 清單與基本資訊 |
| GET | `/v1/worktrees/{id}/changes` | 變更檔案、增減行數、指紋、基準分支 |
| GET | `/v1/worktrees/{id}/diff?path=` | 單檔 diff 與對應指紋 |
| GET | `/v1/worktrees/{id}/tree?path=` | 單層目錄內容 |
| GET | `/v1/worktrees/{id}/file?path=` | 單檔原始碼 |

回應標示 API 版本，版本不相容時 app 提示要更新哪一端。

## 9. 錯誤處理

| 情況 | 行為 |
|---|---|
| Mac 離線或睡眠 | 標示離線，其他 Mac 照常顯示 |
| 裝置已撤銷 | 提示重新配對，保留 review 紀錄 |
| worktree 已刪除 | 提示已不存在，返回首頁 |
| 檔案在讀取期間變動 | 以單檔回應為準，並更新該檔指紋 |
| 單一 repo 的 git 失敗或逾時 | 只在該項目顯示錯誤，可重試 |
| 變更的檔案沒有讀取權限 | 列出檔名並標示無法讀取，其他檔案照常顯示 |
| 指定的主分支不存在 | 改為自動判斷，畫面會標示實際使用的基準 |
| Mac app 沒有目錄權限 | Mac app 標示該目錄，並引導授權 |

## 10. 測試

- **diff 與 worktree**：以真實的暫存 git repo 測試各種變更類型、基準點選擇、無 commit、detached HEAD、目錄外的 worktree，以及含空白與中文的路徑。
- **唯讀**：操作前後比對 repo 與 index，確認沒有被修改。
- **存取限制**：`..`、絕對路徑、指向外部或敏感檔案的 symlink、`.git`、被忽略的檔案、已排除的 repo。
- **配對**：過期、重複使用、嘗試過多、已撤銷、缺少身分標頭。
- **Review 狀態**：反勾、內容改回原樣、閱讀中變動、檔案消失再出現、目錄新增檔案、連線失敗。
- **端對端**：實機 iPhone 透過 Tailscale 連線至少兩台 Mac，其中一台中途離線。

## 11. 開發順序

1. `MMCore` 與 `MMGit`
2. `MMServer` 與配對
3. Mac app
4. iPhone app：配對、首頁、變更
5. iPhone app：檔案瀏覽、review 進度
6. 自動發版
7. 以實際下載安裝的版本做實機端對端驗證

## 12. 自動測試與發版

使用 GitHub Actions 的 macOS 執行環境。

- **平常**：push 與 PR 只跑測試，不編譯完整 app，以節省執行時間。
- **發版**：推送 `v*` 標籤後先跑測試，通過才編譯兩個 app。
  - Mac app 以 Developer ID 簽章並經 Apple 公證，壓縮後放到 GitHub Releases。
  - iPhone app 上傳到 TestFlight，只供內部測試。
- 兩個 app 使用相同版本號，取自標籤。
- 簽章憑證與 App Store Connect API 金鑰存在 GitHub Secrets，由使用者自行設定，只有發版流程能讀取，不寫入 repo 或紀錄。
- 發版需要付費 Apple 開發者帳號，使用者會在 iPhone app 完成後辦理。在此之前以 Xcode 在本機安裝。

## 13. 已知限制

- Mac 睡眠時無法連線，需要使用者自行保持喚醒。
- 啟用 Tailscale HTTPS 後，機器名稱會出現在公開的憑證紀錄，名稱不應包含真名或公司名。
- 敏感檔案以檔名判斷，寫死在一般程式碼裡的密鑰仍會顯示。
- repo 若設定了 git clean filter（例如 Git LFS），計算 diff 時 git 仍可能執行該程式。
- 辦理付費開發者帳號之前，以免費 Apple ID 安裝的 iPhone app 每 7 天要重裝。
- TestFlight 的每個版本 90 天後失效，到期前需要再發一版。
