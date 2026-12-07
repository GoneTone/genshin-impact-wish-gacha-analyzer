# 在 Crowdin 匯出時統一 ARB 的 `@@locale`（短設計）

## 為什麼

Crowdin 每次同步，都會把 ARB 的 `@@locale` 改成自己的語言 ID（`es` → `es-ES`、`pt_BR` → `pt-BR`、`zh_Hans` → `zh-CN` 等）。CI 的 `tool/normalize_arb_locale.dart` 再改回跟檔名一致，所以沒有翻譯變動時，`l10n` → `master` 會留下淨變更 0 的空 PR（例如 #206），還會多跑一輪 CI。鳴潮姐妹專案也有同樣狀況。

`crowdin.yml` 的 `languages_mapping` 只會改檔名，不會改檔案內容。Crowdin 客服確認這是預期行為，並建議改用匯出處理 app（[社群討論串](https://community.crowdin.com/t/locale-settings-is-not-applied/13571)）。另一個開源 Flutter 專案也遇過一模一樣的問題，並用同樣的做法解決。

## 目標／非目標

- 目標：Crowdin 匯出的 ARB，`@@locale` 已經跟檔名一致。沒有翻譯變動時，Crowdin GitHub 整合不會 commit，也不會開 PR。
- 目標：兩個專案（原神、鳴潮）都設定。
- 非目標：改 `crowdin.yml`（沒有作用）、刪掉 `@@locale`（Crowdin 匯出時還是會自己加回去）。
- 非目標：CI 自動關閉空 PR。這是備案，等確認本方案對 Crowdin GitHub 整合無效時再做。

## 做法比較

1. **Crowdin Custom Post-Export Processor（採用）**：匯出時就把 `@@locale` 改好，從源頭消除空 PR。缺點是設定在 Crowdin 網頁上，CI 看不到。
2. **CI 偵測到沒有變更就關閉 PR 並刪除分支**：設定完全在 repo 裡看得到，但空 PR 還是會先開出來，也還是會多跑一輪 CI。保留當備案。

## 設計

- 新增 `tool/crowdin/normalize_arb_locale.js`：要貼進 Crowdin 的 JS 原始碼，以 repo 裡這份為準，供審查。規則跟 `tool/normalize_arb_locale.dart` 一樣：從檔名 `app_<locale>.arb` 取出 `<locale>`，只改寫 `@@locale` 那一行的值。`crowdin.yml` 有對照的語言（zh-TW、zh-CN、pt-BR）改用 `languageId` 查表（原因見「已知風險」）。檔名不是 `.arb` 的檔案（例如 Android `strings.xml`）原樣放行。
- 在兩個 Crowdin 專案安裝 Custom Post-Export Processor（Project Settings → File Processors），貼上上面的 JS。這一步由使用者在 Crowdin 網頁上操作。
- CI 的正規化步驟保留不動，當作保險：如果有人把 app 移除，頂多又出現空 PR，不會讓建置壞掉。
- 鳴潮版放同一份 JS 跟同一份設計文件，內容對稱。

## 驗證

- 本機：用 node 的 `vm` 模擬沙箱，以實際收到的檔名與 languageId（`app_es.arb`／es-ES、`app_pt.arb`／pt-BR、`app_zh.arb`／zh-CN、zh-TW、`strings.xml`）跑一次 JS，確認輸出正確。
- 實際操作：關掉空 PR 後，在 Crowdin 對 GitHub 整合按 Sync now。2026-12-07 已在鳴潮版驗證：第一版只看檔名，結果 zh_Hans／pt_BR 仍然寫錯；改用 languageId 查表後再同步，沒有開新 PR。

## 留給實作者／已知風險

- 已在鳴潮版實測：Crowdin 傳給 app 的 `fileName` 是用 `%two_letters_code%` 組出來的，**還沒套用** `crowdin.yml` 的 `languages_mapping`（zh-CN 拿到 `app_zh.arb`、pt-BR 拿到 `app_pt.arb`）。所以有對照的語言（zh-TW、zh-CN、pt-BR）改用 `languageId` 查表；這張表要跟 `crowdin.yml` 一致，`crowdin.yml` 新增對照時也要一起改。
- 這個 app 的作者是 Awesome Crowdin，Store 頁面沒有標價。Store 裡有好幾個同名的 app，要選作者是 Awesome Crowdin 的那一個。
- 已驗證：Crowdin GitHub 整合的同步流程會經過 File Processor。如果之後失效，改走備案（CI 自動關閉空 PR）。
