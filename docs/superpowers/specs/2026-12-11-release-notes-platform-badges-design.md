# 更新日誌依平台調整下載徽章

## 意圖

App 內的更新日誌（「新版本」與「目前版本」對話框共用的 `ReleaseNotesContent`）照原樣顯示 GitHub release body 的「下載 Download」段落，兩個平台都看得到 Windows 與 Google Play 兩個徽章。使用者已經在用自己平台的版本，而且兩邊都有 App 內更新，所以同平台的徽章是多餘的。另外，Windows 徽章直接連到 `.exe` 安裝檔，在 Android 上點了只會下載一個不能用的檔案。

鳴潮與原神兩個專案的程式碼結構相同（同一份 `release_notes_content.dart`、同樣的徽章寫法），兩邊要同步修改，並各自開分支、各自提交。

## 目標／非目標／反目標

- 目標：Windows 上不顯示 Windows 徽章；Android 上不顯示 Google Play 徽章，以及只跟 Play 徽章有關的審核提示和商標聲明。
- 目標：Android 上的 Windows 徽章改連到該版本的 GitHub release 頁（`AppRelease.htmlUrl`），不直接下載安裝檔。
- 目標：已發布的舊版本（v1.9.0 起的徽章寫法）不用改 release 內文也會生效。
- 非目標：不改 release 內文的範本，也不加標記。
- 反目標：誤刪正文內容，例如正文中用純文字寫的 Play 網址（v1.9.0 正文就有）。

## 做法

考慮過的兩種方案：

1. **App 端依網址和內容辨識（選定）**：在 `releaseNotesHtml()` 轉成 DOM 後，依平台移除或改寫。舊的 release 也會生效。
2. 在 release 內文加標記（例如 class 或註解），App 只認標記：辨識比較精準，但舊的 release 都沒有標記，不會生效。

選 1 的理由：v1.9.0 到 v1.11.0 的徽章、提示框和商標聲明寫法都一樣，靠網址和內容就能穩定辨識，而且不需要回頭修改舊的 release。

## 設計

- **處理位置**：在 `releaseNotesHtml()` 轉成 DOM 之後，加一道依平台處理的步驟，接在 `_unwrapUnsupported` 和 `linkifyGithubReferences` 附近。平台用既有的 `isAndroidProvider`（`lib/state/platform.dart`）判斷；`ReleaseNotesContent` 要能讀到 provider，並把平台和 release 頁網址傳進來。
- **辨識規則**：只處理「`<a>` 裡面包著 `<img>`」的徽章。
  - Windows 徽章：`href` 是本 repo（`AppRepo.githubUrl`）的 `/releases/download/…`，而且以 `.exe` 結尾。
  - Play 徽章：`href` 的 host 是 `play.google.com`。
- **Windows 版**：只移除 Windows 徽章；Play 徽章、審核提示和商標聲明都保留。
- **Android 版**：
  - 移除 Play 徽章。
  - 移除文字含「Google Play」的提示框（`.markdown-alert`，原文是 `> [!CAUTION]`）。
  - 移除文字含「Google Play」的 `<sub>` 商標聲明。
  - Windows 徽章的 `href` 改成 `AppRelease.htmlUrl`。
- **log**：依 CLAUDE.md 規定埋 log，訊息用英文，帶 tag 和平台。

## 驗收

- 用現有的 release body fixture（`test/helpers/release_body_fixtures.dart`）寫單元測試：
  - Windows：沒有 `.exe` 徽章；Play 徽章、提示框和商標聲明都在。
  - Android：沒有 Play 徽章、提示框和商標聲明；Windows 徽章的連結是 release 頁。
  - 兩個平台都要確認：正文中的 Play 純文字連結仍在。
- 兩個專案都要跑 `fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test`，並全部通過。

## 留給實作者

- 平台和網址參數怎麼傳給 `releaseNotesHtml()`（具名參數或直接傳 `AppRelease`），以最少改動為準。
- 移除徽章後，相鄰徽章之間留下的空白不用特別處理。

## 我做的判斷（未逐條確認）

- Android 上一併移除 `<sub>` 商標聲明，理由是 Play 徽章不顯示後，這行就沒有意義了（使用者已同意設計摘要）。
- 實作內容在兩個專案間完全相同，只有 fixture 名稱（鳴潮 `releaseBodyV1110`／原神 `releaseBodyV190`）和 package 名稱不同。
