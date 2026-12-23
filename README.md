# mm

在 iPhone 上查看多台 Mac 裡各個 git worktree 的變更與原始碼，並記錄 review 進度。連線走 Tailscale，Mac 端只提供讀取。

## 安裝

需要 Xcode 16.4 以上，並在 Xcode 的 Settings › Components 安裝 iOS 平台。

1. 用 Xcode 開啟 `Apps/mm.xcodeproj`，在兩個 target 的 Signing & Capabilities 選擇自己的 Team。
2. 執行 `mm Mac`，每台要查看的 Mac 都要安裝。
3. 接上 iPhone，執行 `mm Phone`。使用免費 Apple ID 時，每 7 天要重新安裝一次。

## 使用

1. Mac 與 iPhone 都安裝 Tailscale 並登入同一個帳號，在 Tailscale 管理頁開啟 MagicDNS 與 HTTPS。啟用 HTTPS 後，機器名稱會出現在公開的憑證紀錄。
2. 在 Mac 的 mm 加入要開放的目錄，底下的 git 專案會自動列出，可個別關閉。
3. 依「連線」頁顯示的指令設定 Tailscale Serve。不要使用 Tailscale Funnel，它會公開到網際網路。
4. 按「顯示配對 QR code」，用 iPhone 的相機掃描並確認。

Mac 睡眠時無法連線。

## 發版

推送 `v1.2.3` 格式的標籤後，GitHub Actions 會先跑測試，再把公證過的 Mac app 放到 GitHub Releases、把 iPhone app 上傳到 TestFlight。需要付費的 Apple 開發者帳號，並先完成：

1. 在 Apple Developer 註冊 App ID：`com.shiningjason.mm.mac` 與 `com.shiningjason.mm.phone`。
2. 在 App Store Connect 建立 iPhone app，並建立角色為 Admin 的 API 金鑰。
3. 在 GitHub repo 建立名為 `release` 的 environment，加入以下 secrets：

| Secret | 內容 |
|---|---|
| `APP_STORE_CONNECT_KEY` | `.p8` 檔案的完整內容 |
| `APP_STORE_CONNECT_KEY_ID` | API 金鑰的 Key ID |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID |
| `APPLE_TEAM_ID` | Team ID |

不需要帳號就能試跑封裝：

```bash
ARCHIVE_ONLY=1 ./scripts/release.sh mac v0.1.0 /tmp/mm-build
```

## 開發

架構、規則與指令見 [CLAUDE.md](CLAUDE.md)，行為見[設計文件](docs/superpowers/specs/2026-12-23-mobile-worktree-review-design.md)。
