# Google Play 應用程式內評分設計

日期：2026-12-04
範圍：鳴潮版與原神版兩個專案，做法完全相同；只影響 Android，Windows 版維持現狀。

## 目的

增加 Google Play 上的評分人數。讓使用者不必離開 App 就能看到 Play 原生的評分視窗，另外提供一個隨時可用的入口，方便想評分的人自己點進去。

## 目標／非目標／反目標

- **目標**：在使用者剛成功看到結果、心情最好的時候，請 Play 顯示評分視窗；設定頁提供一個固定的「到 Google Play 評分」入口。
- **非目標**：追蹤使用者是否真的評分了（API 不會回報）；Windows 版（沒有上架 Microsoft Store）。
- **反目標**：先問「喜歡這個 App 嗎？」再分流（違反 Google Play 政策）；用獎勵換評分；把 `requestReview()` 接在按鈕上（受配額限制，按了可能毫無反應）；在使用者操作到一半時打斷。

## 限制

- 視窗是否出現完全由 Google Play 決定：App 必須從 Play 安裝、帳號名下有這個 App、使用者還沒評過分、沒超過 Google 不公開的時間配額，而且 Play 服務正常。只要有一項不符合，請求就會靜默失敗，App 也拿不到任何結果。
- 只有從 Play 內部測試軌或內部應用程式分享安裝的版本才能測試，模擬器直接跑 debug 版不會出現視窗。

## 做法比較

1. **`in_app_review` 套件（採用）**：用 `requestReview()` 自動請求評分視窗，用 `openStoreListing()` 讓按鈕開啟商店頁，套件名稱會自動帶入。這跟現有用 `in_app_update` 處理 Play 更新的做法一致，Dart 這邊只需要一小段觸發邏輯。代價是多一個第三方依賴。
2. **自己寫 Kotlin 呼叫 Play Review 函式庫**：要透過 MethodChannel 接到 Dart，兩個專案各寫一份 Kotlin 跟 Dart 之間的橋接程式，還要用 release 版驗證 R8 沒有把它移除；開啟商店頁也得自己組網址。好處只有少一個 Dart 依賴，所以不採用。
3. **`rate_my_app` 這類套件**：會先跳出自己的「喜歡這個 App 嗎？」詢問框，踩到反目標，所以排除。

使用者選了做法 1。

## 已定案的行為

### 自動請求（只限 Android）

當喚取紀錄**更新成功**、結果顯示出來時，檢查以下三個條件，全部符合就呼叫 `requestReview()`：

- 成功更新的累計次數 ≥ **2**（從 3 次降到 2 次是使用者的決定）
- 安裝時間滿 **3 天**（用 `package_info_plus` 提供的 `PackageInfo.installTime` 計算）
- 距離上次請求滿 **90 天**；從沒請求過的人視為已符合

已經評過分的人，Google 不會再顯示視窗，App 不需要另外處理。

### 設定頁按鈕（只限 Android）

在「關於」區塊加入「到 Google Play 評分」按鈕。這顆按鈕**一律獨立一行**，放在「查看更新內容／檢查更新」那一列的下面，任何寬度都一樣；Windows 不顯示。

- 樣式：`OutlinedButton.icon`，icon 用 `Icons.star_outline`，跟同一個區塊裡的其他按鈕一致。
- 按下去呼叫 `openStoreListing()`，不受配額限制。
- 按鈕文字新增一條 ARB 字串，31 種語言都要翻譯。

```
手機直向                              手機橫向／平板
┌ ⓘ 關於 ───────────────────────┐    ┌ ⓘ 關於 ─────────────────────────────────────┐
│ 版本 1.x.x                     │    │ 版本 1.x.x      [📄 查看更新內容] [⟳ 檢查更新] │
│ [📄 查看更新內容] [⟳ 檢查更新]  │    │ [☆ 到 Google Play 評分]                        │
│ [☆ 到 Google Play 評分]        │    │ </> Developed by GoneTone                      │
│ </> Developed by GoneTone      │    └────────────────────────────────────────────────┘
└────────────────────────────────┘
```

## 由我決定的細節（可修正）

- **怎樣算「更新成功」**：`UpdateCompleted` 新增 `fromRecordUpdate` 欄位，預設為 `false`，只有「更新喚取紀錄」流程（`_fetchAllBanners`）會設成 `true`。條件是 `fromRecordUpdate && failedBanners.isEmpty`。匯入、更新物品資料、重抓物品圖片、雲端同步補圖這幾個流程都會產生同樣的 `UpdateCompleted`，用其他欄位判斷不出它們的來源，所以要加一個明確的旗標。部分卡池失敗也不計次。
- **觸發時間點**：使用者關掉更新完成的對話框、回到結果畫面那一刻。`app_shell.dart` 開啟 `UpdateProgressDialog` 的 `whenComplete` 正好是這個時間點，不會跟完成對話框疊在一起。如果當下有其他對話框開著（例如新版本通知），這次就跳過，等下一次成功更新再檢查。
- **什麼時候記錄「上次請求時間」**：只要呼叫了 `requestReview()` 就記錄，不管視窗實際有沒有出現，因為 App 根本無從得知。
- **計數器存在哪**：成功次數和上次請求時間存在 `shared_preferences`，沿用 `settings_storage.dart` 的寫法。這兩個值只存在本機，不進雲端同步。
- **既有使用者**：成功次數從新版本開始才累計，過去的更新不會補算；安裝時間照實際的時間算。
- **錯誤處理**：`isAvailable()` 回傳 false 或拋出例外時，靜默略過並寫 warning log。
- **Log**：Logger 名稱用 `app.review`。條件判斷的結果（成功次數、安裝天數、距離上次請求的天數）和請求、略過、失敗都要記錄下來，訊息一律用英文。

## 留給實作者

- 計數與判斷邏輯要放在一個可以替換的 gateway 或 notifier 後面（比照 `PlayUpdateGateway`），讓測試能替換 `in_app_review` 和 `installTime`。
- 測試要涵蓋：三個門檻各自不符合時不會請求；不算成功的 `UpdateCompleted` 不會計次；Windows（`isAndroidProvider == false`）不計次也不請求；按鈕只在 Android 顯示，而且永遠獨立一行。
- 實際顯示的效果要用內部測試軌的版本，在實機上驗證一次。
