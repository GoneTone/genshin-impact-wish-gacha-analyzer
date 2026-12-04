# Dependabot PR 批次合併設計

## 目的

把目前開著的 Dependabot PR 一次整理合併，讓相依套件跟上最新版本，同時不破壞既有功能。驗收標準是 CI 全綠；實機測試（Windows、Android）等全部合併完成後由使用者另外進行。

## 範圍

納入以下 15 個 PR：

- pub：googleapis 17→19（184）、image 4.10.1→4.13.1（183）、fl_chart 1.2.0→1.3.1（174）、synchronized 3.4.2→3.6.1+1（173）、go_router 18.0.1→18.1.4（172）、flutter_riverpod 3.4.3→3.5.0（171）、googleapis_auth 2.3.3→2.3.7（170）、crypto 3.0.7→3.0.8（169）、shared_preferences 2.5.5→2.5.6（161）、url_launcher 6.3.2→6.3.3（159）、flutter_secure_storage 10.3.1→10.3.4（157）
- cargo（`rust/`）：rustls 0.23.40→0.23.46（167）、tokio 1.53.1→1.54.1（164）、hyper-rustls 0.27.9→0.27.10（155，tls-proxy 群組）
- GitHub Actions：download-artifact 7→8（181）

不納入：182（window_manager 0.5→0.7、screen_retriever 0.2→0.4）。screen_retriever 0.4 需要 Dart 3.14（Flutter 3.50），專案目前釘在 Flutter 3.47.5，必須等升級 Flutter 時一起處理。這個 PR 維持開著，不動它。

非目標：不升級 Flutter、不調整 `dependabot.yml`、不修改任何 App 程式碼（除非某個套件升版後 analyze 或 test 失敗，必須修正呼叫端）。

## 做法

考慮過的三種做法：

| 做法 | 取捨 |
|---|---|
| A. 在 GitHub 上逐一合併，每次都 `@dependabot rebase` | 每個套件各有一筆合併紀錄；但 lock 檔會反覆衝突，要跑約 15 輪 CI |
| **B. 整合到同一個分支，開一個 PR**（採用） | 只跑一輪 CI，並可在本機補上 CI 沒做的 Rust 編譯檢查；每個套件仍保留各自的 commit，可以單獨 revert |
| C. 開啟 auto-merge 自動合併 | 本質與 A 相同，還需要先調整 repo 設定 |

使用者選擇 B。

## 執行方式

1. 從 master 開出 `chore/deps-bump` 分支（一般分支，不使用 worktree）。
2. 依序 cherry-pick 15 個 PR 的 commit。`pubspec.lock` 或 `rust/Cargo.lock` 衝突時，不手動合併 lock 檔，而是以 master 版本為基礎，重新執行 `fvm flutter pub get`／`cargo update -p <crate> --precise <version>` 重新產生。`pubspec.yaml` 的版本下限照 Dependabot 的改法保留。
3. 本機檢查：`fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test`，以及 `rust/` 底下的 `cargo check`（CI 不會編譯 Rust，所以在本機補上）。
4. 開一個 PR，標題用英文（例如 `chore(deps): bump pub, cargo and actions dependencies`），描述用繁中，列出納入的 PR 與排除 182 的原因。CI 綠燈後合併。
5. 合併後確認 Dependabot 已自動關閉這 15 個 PR；若有沒被關閉的，再手動關閉。

## 已確認的風險點

- **googleapis 19**：v19 移除的是 `drive` v2，專案只用 `drive/v3` 和 `oauth2/v2`，所以不受影響。PR 的 CI analyze 也已經通過。
- **download-artifact 8**：重大變更有兩項：預設不解壓非 zip 檔，以及 hash 不符時改為直接報錯。`release.yml` 的兩個 upload-artifact@v7 都用預設的 zip 上傳，所以下載行為不變。這部分只有發版時才會實際跑到，PR 的 CI 驗證不到，下次發版時要留意。
- **原生外掛與 Rust**（secure_storage、url_launcher、shared_preferences、tokio、rustls、hyper-rustls）：CI 驗不到執行期行為，留給使用者合併後實機測試。重點流程是抓祈願網址（Rust 代理／TLS）、雲端同步、開外部連結，以及設定與憑證的保存。

## 交給執行者判斷

- cherry-pick 的順序；建議依 pub → cargo → actions 的順序，各組內再依 PR 編號由小到大。
- 若某個套件升版後本機 analyze 或 test 失敗、又無法以小幅修正呼叫端解決，就把該 PR 從這次的範圍中拿掉並保持開著，在 PR 描述中註明原因，不要硬修。
