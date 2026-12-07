# Windows 軟體內下載並安裝更新（設計）

## 目的與動機

目前 Windows 版檢查到新版本時，新版本對話框的「前往下載」只會開 GitHub Release 頁，使用者要自己找安裝檔、下載、執行、一路按「下一步」。Android 版早已透過 Google Play 在 App 內更新。這次讓 Windows 版也能在軟體內完成：下載、驗證、安裝、重新開啟新版，使用者只需要按「更新」→「安裝並重新啟動」→ UAC「是」。

鳴潮姐妹專案（`wuthering_waves_convene_gacha_analyzer`）先實作並實機驗證，本專案（原神）移植其最終狀態，行為與畫面一致。本文件自鳴潮版複製，專屬值（AppId、exe、安裝檔名、路徑）已換成原神的值。

## 目標／非目標／反目標

- 目標：Windows 版從新版本對話框到新版開啟，全程不需開瀏覽器、不需操作安裝精靈。
- 目標：下載的安裝檔一定經過 SHA-256 驗證才執行。
- 目標：失敗時有退路：提示並附「前往 GitHub」按鈕，原本的手動流程仍可用。
- 目標：鳴潮、原神兩個專案都做，行為對稱。
- 非目標：Android 更新流程（Play 應用程式內更新）不變，只共用 SnackBar 排版元件（見下）。
- 非目標：程式碼簽章、免 UAC 的 per-user 安裝、差量更新、背景自動下載（使用者沒按「更新」就不下載）。
- 非目標：下載預計剩餘時間（安裝檔約 16～18 MB，數秒到十幾秒就下完，估計值不穩定，且要多 31 語字串）。
- 反目標：
  - 新安裝的使用者（從 GitHub 手動下載安裝檔）體驗有任何改變。
  - 重開的新版以系統管理員身分執行（拖放、檔案權限、若由另一個管理員帳號同意 UAC 還會讀到別人的 `%APPDATA%`，紀錄看起來全空）。
  - 軟體被強制結束（會留下系統代理沒還原、使用者斷網；資料寫到一半）。
  - 使用者按了 UAC「否」或安裝失敗後，畫面上什麼都沒有。

## 已知限制

- 安裝檔沒有程式碼簽章且 `PrivilegesRequired=admin`，所以 UAC 一定會跳一次，並顯示「未知的發行者」。軟體自己下載的檔案沒有 Mark-of-the-Web，不會被 SmartScreen 攔。
- 已經發出去的舊版本仍只能開 GitHub；要從包含此功能的版本開始，之後的更新才會在軟體內完成。
- 安裝檔在驗證之後、以管理員身分執行之前，一直放在使用者可寫的資料夾（`/LOG` 也寫在那裡），所以已經以同一個使用者身分執行的惡意程式可以趁這段時間換掉它。接受這個風險：安裝檔本來就沒有簽章，UAC 也分辨不出真假。之後若要加強，可以讓啟動程式以 `FileShare.Read` 開著檔案、在那裡再算一次雜湊後才執行。

## 考慮過的做法

### 一、安裝過程讓使用者看到多少（使用者選 A）

- **A. 靜默安裝並自動重開（採用）**：軟體內下載，按「安裝並重新啟動」→ UAC → 小進度視窗 → 新版自動開啟。最接近「在軟體內更新」。
- B. 下載完開一般安裝精靈：不用改安裝流程，但只省掉「開網頁、找檔案、下載」，使用者仍要一路按「下一步」。

### 二、軟體在什麼時候、怎麼關閉（使用者選 A）

- **A. 軟體先自己正常關閉，交給隱藏的啟動程式（採用）**：啟動程式（一般權限）執行安裝檔並等它結束，**不論結果**都把軟體開回來。按「是」開回新版；按「否」或安裝失敗開回舊版，啟動時偵測到已下載的安裝檔，再顯示「新版本已下載完成」。重開一律是一般權限，因為啟動程式本身就是一般權限。軟體走正常關閉流程，原神版的系統代理能還原。代價：UAC 按「否」時，軟體會關掉再自己開回來（閃一下）。
- B. 軟體保持開著，由安裝程式透過 Restart Manager 關閉：UAC 按「否」時軟體完全不動，但要靠外部機制關 Flutter 視窗，不保證能正常收尾（代理、寫入中的資料）。

### 三、安裝畫面（使用者選 `/SILENT`）

- **`/SILENT`（採用）**：顯示 Inno Setup 的「正在安裝」頁（與一般精靈同大小約 600×460，只有進度條，沒有「下一步」），裝完自動關閉。加 `/NOCANCEL` 拿掉「取消」按鈕。已實際編譯測試安裝檔驗證過畫面。
- `/VERYSILENT`：完全無畫面，但軟體關閉到新版開啟之間有 10～20 秒空白，使用者會以為當掉。

安裝畫面語言**跟著 Windows 顯示語言**（Inno 預設行為），不另外傳 `/LANG`（使用者決定）。

## 使用者流程與畫面

1. **新版本對話框**：Windows 的主按鈕由「⤓ 前往下載」改為與 Android 相同的「更新」（`updateButtonUpdate`，icon `Icons.system_update_alt`）。「跳過此版本」「稍後再說」不變。按下後對話框關閉、開始背景下載。
2. **下載中**：沿用 Android 的常駐下載進度 SnackBar（`PlayDownloadProgressBar` 同一種呈現：「正在下載新版本...」、百分比、進度條、「已下載／總大小 MB」）。下載時軟體照常可用。
3. **下載完成**：常駐 SnackBar「新版本已下載完成」＋按鈕「**安裝並重新啟動**」（新字串，僅 Windows；Android 維持「重新啟動」）。不按就一直留著；下次開軟體時也會再出現，不必重新下載。
4. **按下按鈕**：再驗證一次 SHA-256 → 啟動隱藏啟動程式 → 軟體正常關閉 → UAC（系統畫面）→ 小進度視窗 → 新版自動開啟。
   - UAC 按「否」或安裝失敗：舊版自動開回來，第 3 步的提示再出現。
5. **下載或驗證失敗**：SnackBar「目前無法在軟體內更新，請到 GitHub 下載新版本。」＋按鈕「前往 GitHub」（開 `releases.first.htmlUrl`），幾秒後自動消失。版面同 Android 的 `updateInAppUnavailable` SnackBar，只換文字與連結。

### SnackBar 按鈕排版統一（兩平台）

現況：「下載完成」用 Flutter `SnackBarAction`（固定同一行右側、文字不換行，長翻譯會溢出）；「無法在 App 內更新」把按鈕放進 content、固定換到下一行（`app_shell.dart` 內有註解說明原因）。兩者位置不同。

改為：抽出共用的 SnackBar 內容元件，三條 SnackBar（下載完成、Windows 失敗、Android 失敗）都用它，**Android 一併套用**。排法：文字與按鈕放得下就同一行（按鈕靠右），放不下按鈕換到下一行靠右；按鈕文字可換行、不溢出。Android「下載完成」在空間夠時外觀不變；Android「失敗」在寬螢幕上按鈕會從第二行移到同一行。

### 實機測試後的修正（使用者確認，2026-12-07）

第一輪實機測試後，使用者回報並決定：

1. **常駐提示改成底部狀態列，不再用 SnackBar（兩平台）**：「下載中」與「已下載完成」會一直留著，用 SnackBar 會蓋住下面的內容。改成 app shell 版面裡的底部狀態列：位置與外觀跟原本的 SnackBar 一樣在底部（頁尾之上），但它佔版面高度，內容區自動變矮，捲到底不會被遮住，手機單手按得到。「無法在軟體內更新」幾秒就消失，維持 SnackBar。
2. **下載中與已下載完成的文字加上版本號（兩平台）**：「正在下載新版本 v1.11.0...」、「新版本 v1.11.0 已下載完成」。Android 只有在 Play 版本代碼能換算成 tag 時顯示版本號，換算不出來時沿用原本不含版本號的文字。
3. **按「安裝並重新啟動」後不能看起來像當機**：啟動安裝程式後立刻隱藏視窗，再在背景收尾結束。
4. **不能出現主控台視窗**：不再經過 `cmd.exe`，改以 Windows API 用「不建立視窗」的方式直接啟動 PowerShell。
5. **「無法在軟體內更新」也放進底部狀態列（兩平台，第二輪實測後決定）**：原本的 SnackBar 4 秒就消失，附的「前往 GitHub／前往 Google Play」按鈕常來不及按。改成與「下載中」「已下載完成」同位置、同外觀，另有關閉按鈕（✕，tooltip 用 Flutter 內建的「關閉」字樣，不新增字串）；一直顯示到使用者按動作按鈕、按關閉，或再次按「更新」為止。此項取代上面第 1 點「失敗提示維持 SnackBar」的說法。

## 技術設計

### 1. Release 資料加上安裝檔資訊

`AppRelease`（`lib/services/app_release_checker.dart`）加上安裝檔 asset 資訊：下載網址（`browser_download_url`）、大小（`size`）、SHA-256（GitHub asset 的 `digest` 欄位，格式 `sha256:<hex>`；已確認兩專案最新 release 都有）。

- 挑選規則：asset 名稱符合本專案安裝檔命名 `<產品名>-Setup-<version>.exe`（對應 `installer.iss` 的 `OutputBaseFilename`）。
- 找不到符合的 asset，或 `digest` 缺漏／不是 sha256 → 視為「無法在軟體內更新」，按「更新」直接走失敗 SnackBar（第 5 步）。不 fallback 成不驗證。

### 1.5 安裝位置與提供條件（使用者確認）

安裝檔會裝到 Inno 記錄的安裝位置（`UsePreviousAppDir`）。若重開的是目前執行中的 exe，兩者不同時（資料夾被複製到別處執行）會變成「裝了新版、開回舊版、又提示已下載」的無限循環。所以**重開的一律是登錄檔記錄的安裝位置裡的 exe**，不是 `Platform.resolvedExecutable`：

- 安裝位置：登錄檔 `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{AppId}_is1` 的 `InstallLocation`（64 位元安裝，位於 64-bit registry view，不是 `WOW6432Node`），exe 名稱為 `installer.iss` 的 `MyAppExeName`。在軟體關閉前讀好，傳給啟動程式。
- 提供條件：release mode **且**有上述安裝紀錄。
- 各情況：
  - 一般安裝：安裝位置就是目前資料夾，行為同前。
  - 資料夾被複製／搬到別處執行，但電腦上有安裝紀錄：照常在軟體內更新；新版裝到原安裝位置、重開那裡的新版。被複製的那份不更新。
  - 安裝位置資料夾被手動刪掉但登錄檔還在：安裝檔在原位置重裝，從那裡重開。
  - 沒有安裝紀錄（整個資料夾拷到別台電腦）：維持現在的行為（「⤓ 前往下載」開 GitHub），避免在使用者不知情下做一次全新安裝。
  - debug mode（`flutter run`）：刻意不提供，維持「前往下載」，避免開發時把正式安裝的版本換掉。要測此流程用 release 版。
- 因此 `updateButtonDownload` **保留**，不移除。
- 讀登錄檔的方式由實作決定（既有 `ffi`、Rust `windows` crate 等），不新增依賴為原則。

### 2. 下載

- 位置：應用程式快取資料夾下的 `update\`（`getApplicationCacheDirectory()`，Windows 為 `%LOCALAPPDATA%\tw.reh\<product>\update\`，WebView2 快取也在同一層）。不用 `%TEMP%`：Windows 存放空間感知會清掉，與「下次開啟不必重新下載」衝突。
- 以 `http`（既有依賴）串流下載到 `.part` 暫存檔，完成後計算 SHA-256（`crypto` 既有依賴），相符才改名為正式檔名；不符刪除並走失敗流程。
- 進度以 bytes／total 提供給 SnackBar 進度條。
- 同時只允許一個下載；重複按「更新」不重複下載。

### 3. 狀態與 UI 接線

- 新增 Windows 用的下載 notifier，階段與 `PlayDownloadPhase`（`lib/state/play_update_download.dart`）對齊：idle／downloading／downloaded／failed，另提供進度。是否與 Play 共用同一個 enum／listener 由實作決定，但 `app_shell.dart` 的下載狀態呈現邏輯要兩平台共用，不要複製一份。
- `PlayDownloadProgressBar` 目前讀 `playDownloadProgressProvider`；改成可吃兩平台進度來源（實作決定做法），沿用同一個元件。
- `NewVersionDialog` 的 Windows 分支：符合提供條件時改呼叫下載 notifier、按鈕為「更新」；不符合時維持「前往下載」開網頁（見 1.5）。

### 4. 啟動時偵測已下載的安裝檔

對齊 Android `_checkAndroid` 的 `info.downloaded` 分支：

- 啟動自動檢查（`AppReleaseNotifier.check`）拿到最新 release 後，若 `update\` 內已有同名安裝檔且 SHA-256 與**這次從 GitHub 取得的 digest** 相符 → 直接進入 downloaded 狀態、顯示「新版本已下載完成」SnackBar，不跳新版本對話框（跳過版本設定在此情況不適用，與 Android 相同）。
- 版本檢查失敗（離線等）→ 不提供安裝已下載的檔案（沒有可信的 digest 可比對）。
- 清理：`update\` 內版本 ≤ 目前版本的安裝檔、已不是最新 release 的舊安裝檔、殘留 `.part`、安裝 log 在啟動時刪除。

### 5. 安裝與重開

按「安裝並重新啟動」時：

1. **再驗證一次** SHA-256（對照目前 `ReleaseAvailable` 裡的 digest）。不符 → 刪檔、走失敗 SnackBar。檔案放在使用者可寫的資料夾、即將以管理員身分執行，所以執行前一定要重驗。
2. 若有進行中的祈願紀錄更新或擷取（系統代理），不執行安裝。實務上更新紀錄時有不可關閉的進度 dialog 蓋住，按不到 SnackBar；實作時確認這點成立，不成立就在按下時擋下並提示。
   - 背景雲端同步（`lib/state/cloud_sync.dart`，啟動、資料變動 debounce、busyRetry 觸發）**不另外擋或等**（設計者決定）：效果等同使用者自己按 ✕ 關閉；而且軟體裝完會立刻重開，啟動時本來就會觸發同步，中斷或尚未送出的同步會在重開後補上。
3. 以**分離（detached）、無主控台視窗**的方式啟動隱藏啟動程式，以一般權限：
   - 執行安裝檔：`/SILENT /SUPPRESSMSGBOXES /NORESTART /NORESTARTAPPLICATIONS /NOCANCEL /LOG="<update>\install.log"`，並等它結束。`/NORESTARTAPPLICATIONS` 是必要的：若舊程式還沒完全結束而被 `CloseApplications` 的 Restart Manager 關掉，Inno 預設會在裝完後把它以提權身分重開，跟啟動程式的重開重複。
   - 結束後（不論結束碼）以一般權限啟動**安裝位置**裡的 exe（見 1.5，不是 `Platform.resolvedExecutable`）。
   - 啟動程式的具體形式（`cmd.exe /c` 或其他）由實作決定，條件是：沒有可見主控台視窗、路徑含空白能正確處理、不需額外安裝任何東西。
4. 軟體走**正常關閉流程**（關視窗，讓 Flutter／Rust 正常收尾），不用 `exit(0)`。

安裝檔由一般權限的啟動程式執行，Inno Setup 會自行以 `runas` 重啟為提權程序並等待（已查 Inno 原始碼：非提權程序呼叫 `ShellExecuteEx` "runas"、等待提權程序並回傳其結束碼；使用者按 UAC「取消」時中止）。所以 UAC 由安裝檔自己跳，啟動程式不需要提權。

### 6. 安裝檔（`installer.iss`）

- 鳴潮（姐妹專案）：**不需修改**。既有 `[Run]` 的 `skipifsilent` 讓靜默安裝不自己開程式（由啟動程式重開，避免開兩次或以管理員身分開）；已有 `CloseApplications=yes` 作為軟體尚未完全結束時的保險；`PrepareToInstall` 會結束 `capture_helper.exe` 並卸載 WinDivert；安裝階段沒有 `MsgBox`。
- 原神（本專案）：補上 `CloseApplications=yes`（原本沒有）；既有 `[Run]` 同樣有 `skipifsilent`。`InitializeSetup` 偵測到舊 Electron 版時會 `MsgBox(MB_YESNO)` 詢問是否先移除。`[Code]` 裡的 `MsgBox` 不受 `/SUPPRESSMSGBOXES` 影響（Inno 只會略過 `SuppressibleMsgBox`），所以電腦上同時裝著舊 Electron 版時，軟體內更新的靜默安裝仍會跳出這個詢問：按「是」先移除舊版再安裝；按「否」取消安裝，啟動程式開回舊版、再顯示「新版本已下載完成」。只影響兩版並存的少數使用者，暫不修改。
- 新安裝不受影響：手動執行安裝檔走一般精靈，以上都不改變它的行為。

### 7. 字串（31 語全翻）

新增：
- `updateInstallRestartAction`：「安裝並重新啟動」
- Windows 失敗訊息：「目前無法在軟體內更新，請到 GitHub 下載新版本。」
- 「前往 GitHub」

`updateButtonDownload` 保留（非正式安裝仍會用到）。各語用語依既有翻譯慣例；省略號用 ASCII `...`。

### 8. Log

Logger 命名沿用 `release` 樹（例如 `release.download`、`release.install`），訊息英文，帶 tag、asset 名稱、bytes、HTTP status、digest 是否相符、啟動程式是否成功啟動等 context。下載網址為公開 GitHub 網址，無需脫敏。啟動時若發現上次的 `install.log` 且安裝檔仍待安裝（代表上次沒裝成），把 log 摘要寫進 app log 再刪除，方便使用者匯出 log 時定位失敗原因（摘要範圍由實作決定）。

## 與鳴潮版的差異

兩專案的相關檔案（`app_release_checker.dart`、`app_release.dart`、`play_update_download.dart`、`play_download_progress.dart`、`new_version_dialog.dart`、`app_shell.dart` 的 listener）目前幾乎一致（`app_release_checker.dart` 只差排序寫法）。差異點：

- 產品名、安裝檔名、快取資料夾名不同（本專案為 `genshin_impact_wish_gacha_analyzer`；AppId `{50C50DF7-CB14-4D51-9618-0E5116DDA065}`、exe `genshin_impact_wish_gacha_analyzer.exe`、安裝檔 `Genshin_Impact_Wish_Gacha_Analyzer-Setup-<version>.exe`）。
- 原神用系統代理（`rust/src/sys_proxy.rs`，`SysProxyGuard` Drop 還原；啟動時另有 `cleanupStaleProxy` 保險），鳴潮用 WinDivert helper。
- 原神 `installer.iss` 要補 `CloseApplications=yes`；有 Electron 舊版偵測 MsgBox（見上）。
- app shell 版面：鳴潮的頁尾放在 `Scaffold.bottomNavigationBar`，Scaffold 會替內容區拿掉底部安全區；原神的頁尾在 `Scaffold.body` 的 `Column` 裡、內容區下方，所以底部狀態列在有頁尾時要另外以 `MediaQuery.removePadding(removeBottom: true)` 拿掉底部安全區，避免手機直向在手勢列上多墊一次（手機橫向沒有頁尾，狀態列照樣自己避開手勢列）。

實作順序：鳴潮先完成並驗證，再移植到原神。

## 驗收

- `fvm flutter analyze`、`fvm flutter test` 全綠（兩專案）。
- 單元測試：提供條件判斷（有安裝紀錄／無紀錄／debug）、重開路徑取自安裝位置、asset 挑選與 digest 解析（含缺 digest）、下載完成後驗證成功／失敗、啟動時偵測已下載檔案（digest 相符／不符／版本檢查失敗）、清理舊檔、安裝前重驗失敗。
- 版面測試：共用 SnackBar 元件在寬／窄寬度與長字串（例如德文）下不溢出、按鈕位置符合「同一行或換行靠右」；新版本對話框 Windows 按鈕文字。Android 的兩條 SnackBar 也要有對應測試。
- 實機端對端（release 版）：以 `--build-name` 建一個比最新 release 舊的版本並安裝，在軟體內更新到 GitHub 上的最新 release（既有 release 的安裝檔不需任何修改就能驗證此流程）。確認：
  - 按「是」：小進度視窗、無「取消」、新版自動開啟，且**新版不是以系統管理員身分執行**。
  - 按「否」：舊版自動開回，出現「新版本已下載完成」。
  - 竄改已下載的安裝檔後按「安裝並重新啟動」：被擋下、顯示失敗 SnackBar。
  - 下載完不安裝、關掉重開：直接出現「新版本已下載完成」，不重新下載。
  - 原神：擷取後關閉更新，系統代理有還原。
  - 把安裝資料夾複製到別處執行並更新：新版裝在原安裝位置並從那裡開啟，不循環。
- Android：Play 更新流程行為不變（只有 SnackBar 排版），跑相關測試。

## 留給實作決定

- 下載 notifier 與 Play notifier 是否共用 enum／抽象、`PlayDownloadProgressBar` 如何接兩種進度來源。
- 共用 SnackBar 元件的實作方式（`OverflowBar`、`Wrap` 或自訂 layout），只要符合上述排版規則。
- 隱藏啟動程式的具體形式與參數引號處理。
- 下載逾時、重試次數、`.part` 是否支援續傳（不要求續傳）。
- `install.log` 摘要的擷取範圍。
