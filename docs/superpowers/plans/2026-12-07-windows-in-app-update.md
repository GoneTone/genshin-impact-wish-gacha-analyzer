# Windows 軟體內下載並安裝更新 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Windows 版在新版本對話框按「更新」後，於軟體內下載 GitHub Release 安裝檔、驗證 SHA-256、靜默安裝並重開新版。本專案（原神）自鳴潮姐妹專案移植最終狀態（見 Task 8）；本文件自鳴潮版複製，專屬值已換成原神的值。

**Architecture:** 把 Android 既有的「下載狀態 → SnackBar」管線（`PlayDownloadPhase`、進度條、`app_shell` listener）改成平台中立的名稱，Windows 新增一個同介面的 `WindowsUpdateNotifier`。下載／驗證／啟動程式腳本／讀安裝位置是純函式服務；notifier 只負責串接與狀態。安裝時由 PowerShell 隱藏啟動程式執行 Inno 安裝檔並重開安裝位置的 exe，軟體自己用 `exitApplication` 正常結束。

**Tech Stack:** Flutter（fvm 釘版）、Riverpod 3（`Notifier`）、`http`、`crypto`、`ffi`（advapi32 `RegGetValueW`）、Inno Setup 6、Windows PowerShell 5.1。

**Spec:** `docs/superpowers/specs/2026-12-07-windows-in-app-update-design.md`

## Global Constraints

- 所有 Flutter／Dart 指令經 `fvm`；commit 前依序 `fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`），先確認結束碼為 0 再另步 commit（不要 `| tail && git commit`）。
- 不 push；commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- 所有宣告（含 private）要有一行 `///` dartdoc；註解／dartdoc 繁中全形標點；log 訊息一律英文，Logger 名稱 `release.download`／`release.install`（沿用 `release` 樹）。例外用 `warning('...', e, st)`，不要把 `$e` 串進訊息。
- 新增或改動的 ARB 字串 **31 語全翻**，用各語官方用語；省略號一律 ASCII `...`；template 是 `lib/l10n/app_zh.arb`（繁中）。
- 不新增 pub 依賴。
- Android 行為除了 SnackBar 排版外不得改變；共用程式碼改動要有 Android 測試鎖住。
- 安裝檔參數固定為：`/SILENT /SUPPRESSMSGBOXES /NORESTART /NORESTARTAPPLICATIONS /NOCANCEL /LOG="<update dir>\install.log"`；不傳 `/LANG`。
- 下載資料夾：`getApplicationCacheDirectory()` 下的 `update`（Windows：`%LOCALAPPDATA%\tw.reh\<product>\update\`）。
- 重開的 exe 一律是登錄檔 `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{<AppId>}_is1` 的 `InstallLocation`（64-bit view）加 exe 名稱，不是 `Platform.resolvedExecutable`。
- 原神 AppId `{50C50DF7-CB14-4D51-9618-0E5116DDA065}`、exe `genshin_impact_wish_gacha_analyzer.exe`、安裝檔名 `Genshin_Impact_Wish_Gacha_Analyzer-Setup-<version>.exe`（皆須與 `scripts/build_installer/installer.iss` 一致）。

## Review Focus

1. 使用者名稱或安裝路徑含空白、中文、單引號（如 `C:\Users\O'Brien 王\...`）→ 啟動程式仍能執行安裝檔並重開。測試在 Task 4。
2. 下載途中斷線或伺服器中斷串流 → 不留下 `.part` 或半個安裝檔，狀態變 failed；下次啟動不會誤用殘檔。測試在 Task 4、5。
3. 回應沒有 `Content-Length` → 進度條為不確定狀態，不出現除以零或 `NaN%`。測試在 Task 4。
4. 連按兩次「更新」或「安裝並重新啟動」→ 只下載一次、只啟動一次啟動程式。測試在 Task 5。
5. 已下載 v1.12.0 但沒裝，之後 GitHub 出了 v1.13.0 → 舊檔被清掉、重新下載新版，不會裝到舊版。測試在 Task 5。

---

### Task 1: 下載狀態型別改為平台中立名稱（機械重構）

**Files:**
- Create: `lib/state/update_download.dart`
- Modify: `lib/state/play_update_download.dart`、`lib/services/play_update.dart:139-150`、`lib/widgets/play_download_progress.dart` → 改名 `lib/widgets/update_download_progress.dart`（`git mv`）、`lib/pages/app_shell.dart`、`lib/state/app_release.dart`、`lib/widgets/dialogs/new_version_dialog.dart`
- Test: 既有 `test/state/play_update_download_test.dart`、`test/state/app_release_test.dart`、`test/pages/app_shell_test.dart`、`test/widgets/dialogs/new_version_dialog_test.dart` 只跟著改名

**Interfaces:**
- Produces（`lib/state/update_download.dart`）：
  - `enum UpdateDownloadPhase { idle, downloading, downloaded, failed }`（自 `PlayDownloadPhase` 搬移改名，dartdoc 改成平台中立）
  - `typedef UpdateDownloadProgress = ({int bytes, int total});`（自 `PlayDownloadProgress` 改名；`total <= 0` 代表未知）
  - `final updateDownloadProgressProvider = Provider<UpdateDownloadProgress?>(...)`：目前回傳 `ref.watch(playDownloadProgressProvider).value`（Task 5 才加 Windows 分支）
- Produces：`UpdateDownloadProgressBar`（原 `PlayDownloadProgressBar`），改讀 `updateDownloadProgressProvider`

- [ ] **Step 1: 搬移與改名**，用 IDE／`git mv`＋全域取代，不改任何行為。
- [ ] **Step 2: 驗證** `fvm flutter analyze` → `No issues found!`；`fvm flutter test` → `All tests passed!`（測試數與改名前相同）。
- [ ] **Step 3: Commit** `refactor(update): rename Play download types to platform-neutral names`

---

### Task 2: SnackBar 文字＋按鈕共用排版元件，套用到 Android 兩條 SnackBar

**Files:**
- Create: `lib/widgets/snack_bar_action_content.dart`
- Modify: `lib/pages/app_shell.dart:173-223`（「已下載」改用新元件取代 `SnackBarAction`；「無法在 App 內更新」改用新元件取代手寫 Column；移除已無用的註解）
- Test: `test/widgets/snack_bar_action_content_test.dart`、`test/pages/app_shell_test.dart`

**Interfaces:**
- Produces：`class SnackBarActionContent extends StatelessWidget { const SnackBarActionContent({super.key, required String message, required String actionLabel, required VoidCallback onPressed}); }`
  - 排法：文字與按鈕放得下就同一行（文字靠左、按鈕靠右）；放不下時按鈕換到下一行靠右；按鈕文字可換行；按鈕顏色沿用現行 `theme.snackBarTheme.actionTextColor ?? theme.colorScheme.inversePrimary`。
  - 按下時先 `ScaffoldMessenger.of(context).hideCurrentSnackBar(reason: SnackBarClosedReason.action)` 再呼叫 `onPressed`（與現行失敗 SnackBar 行為一致）。
  - layout 方式由實作決定（`OverflowBar`、自訂 `MultiChildLayoutDelegate` 等）。

- [ ] **Step 1: 寫失敗的元件測試**（放在 `Scaffold` 的 `SnackBar(content: ...)` 裡渲染）

```dart
testWidgets('fits on one row: button right of text, vertically centered', ...);
// Size(800, 600)，message '新版本已下載完成'、actionLabel '安裝並重新啟動'
// expect: (button.center.dy - text.center.dy).abs() < 2
// expect: button.right 接近 SnackBar 內容右緣（誤差 < 2）

testWidgets('wraps the button to the next row, right-aligned, when too long', ...);
// Size(320, 640)、textScale 1.3，message 'Das Update wurde heruntergeladen'、actionLabel 'Installieren und neu starten'
// expect: button.top >= text.bottom；button.right 接近內容右緣
// expect: tester.takeException() isNull

testWidgets('tap hides the snackbar then calls onPressed', ...);
```

- [ ] **Step 2: 跑測試確認失敗** `fvm flutter test test/widgets/snack_bar_action_content_test.dart` → FAIL（找不到 `SnackBarActionContent`）
- [ ] **Step 3: 實作 `SnackBarActionContent`**，並改 `app_shell.dart` 兩條 Android SnackBar 使用它。
- [ ] **Step 4: 跑測試** 新測試與 `test/pages/app_shell_test.dart` 全過；既有 'downloaded update shows a persistent restart snackbar' 仍以 `find.text(l.updateRestartAction)` 點得到，'in-app update failure offers Google Play' 六種 locale／縮放都無例外。
- [ ] **Step 5: Commit** `refactor(update): share snackbar action layout across update snackbars`

---

### Task 3: Release 資料帶安裝檔資訊

**Files:**
- Create: `lib/data/windows_installer.dart`
- Modify: `lib/services/app_release_checker.dart`（`AppRelease`、`fetchNewerReleases`、`fetchReleaseByVersion`）
- Test: `test/services/app_release_checker_test.dart`

**Interfaces:**
- Produces（`lib/data/windows_installer.dart`）：`class WindowsInstaller`（private ctor）
  - `static const String appId = '{50C50DF7-CB14-4D51-9618-0E5116DDA065}';`
  - `static const String exeName = 'genshin_impact_wish_gacha_analyzer.exe';`
  - `static String fileName(String version) => 'Genshin_Impact_Wish_Gacha_Analyzer-Setup-$version.exe';`
  - dartdoc 註明三者須與 `installer.iss` 的 `MyAppId`／`MyAppExeName`／`OutputBaseFilename` 一致。
- Produces（`app_release_checker.dart`）：
  - `class InstallerAsset { const InstallerAsset({required String name, required Uri url, required int size, required String? sha256}); }`，`sha256` 為 64 字元小寫 hex；`digest` 缺漏或不是 `sha256:<64 hex>` 時為 `null`。
  - `AppRelease` 新增 `final InstallerAsset? installer;`（建構子參數 `this.installer`，可省略）。從 `assets[]` 挑 `name == WindowsInstaller.fileName(version)` 的那筆；沒有則 `null`。

- [ ] **Step 1: 寫失敗的測試**

```dart
test('picks the installer asset matching the version and parses its digest', ...);
// assets: [{name: 'Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.2.0.exe', browser_download_url: 'https://github.com/o/r/releases/download/v1.2.0/x.exe', size: 18000000, digest: 'sha256:D92E...(64 hex 大寫)'}, {name: 'other.zip', ...}]
// expect: installer.name == 'Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.2.0.exe'
// expect: installer.size == 18000000；installer.sha256 == 小寫 64 hex

test('installer sha256 is null when digest is missing or not sha256', ...);
// digest: null / 'sha512:...' / 'sha256:xyz'
test('installer is null when no asset matches the version', ...);
test('fetchReleaseByVersion also parses the installer asset', ...);
```

- [ ] **Step 2: 跑測試確認失敗** `fvm flutter test test/services/app_release_checker_test.dart`
- [ ] **Step 3: 實作**（`assets` 不是 List、項目缺欄位時略過該項，不讓整筆 release 失敗）
- [ ] **Step 4: 跑測試確認通過**
- [ ] **Step 5: Commit** `feat(update): parse installer asset and digest from GitHub releases`

---

### Task 4: Windows 更新服務（下載驗證、啟動程式、安裝位置）

**Files:**
- Create: `lib/services/windows_update.dart`
- Test: `test/services/windows_update_test.dart`

**Interfaces:**
- Consumes：`InstallerAsset`（Task 3）、`UpdateDownloadProgress`（Task 1）
- Produces：
  - `sealed class InstallerDownloadError implements Exception`，子類 `InstallerDownloadHttp(int status)`、`InstallerDownloadNetwork()`、`InstallerDigestMismatch()`、`InstallerDigestMissing()`
  - `Future<File> downloadInstaller({required http.Client client, required InstallerAsset asset, required Directory dir, required void Function(UpdateDownloadProgress) onProgress})`：串流寫入 `<dir>/<asset.name>.part`，同時以 `sha256.startChunkedConversion` 算雜湊；相符才 rename 成 `<dir>/<asset.name>` 並回傳；任何失敗刪除 `.part` 後拋 `InstallerDownloadError`。`asset.sha256 == null` 時不發請求直接拋 `InstallerDigestMissing`。`total` 取 `StreamedResponse.contentLength ?? 0`。
  - `Future<bool> installerMatches(File file, String sha256Hex)`：檔案存在且雜湊相符。
  - `String buildLauncherScript({required String installerPath, required String logPath, required String appExePath})`：產生 PowerShell 腳本（下方）。
  - `Future<void> startLauncher(String script, {ProcessStarter start = Process.start})`：`start('powershell.exe', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', script], mode: ProcessStartMode.detached)`；`typedef ProcessStarter` 與 `Process.start` 簽名相同（參照 `lib/services/android/root_shell.dart:50` 的注入寫法）。
  - `String? readInstallLocation(String appId)`：FFI 呼叫 advapi32 `RegGetValueW(HKEY_LOCAL_MACHINE, r'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\' + appId + '_is1', 'InstallLocation', RRF_RT_REG_SZ | RRF_SUBKEY_WOW6464KEY, ...)`；非 Windows、找不到、空字串時回 `null`。用既有 `ffi` 套件（`calloc`、`toNativeUtf16`）。這個函式只在 Task 7 實機驗證，不寫單元測試。

啟動程式腳本（單引號字串，內含的 `'` 一律替換成 `''`；不得出現雙引號以外的跳脫需求）：

```powershell
Start-Process -FilePath '<installerPath>' -ArgumentList '/SILENT','/SUPPRESSMSGBOXES','/NORESTART','/NORESTARTAPPLICATIONS','/NOCANCEL','/LOG="<logPath>"' -Wait
Start-Process -FilePath '<appExePath>'
```

- [ ] **Step 1: 寫失敗的測試**（`MockClient.streaming` 模擬下載，檔案寫在 `Directory.systemTemp.createTempSync()`）

```dart
test('downloads to .part, verifies sha256, renames and reports progress', ...);
// body 300 KB、contentLength 給定 → 最後一次 onProgress bytes == total == 307200；回傳檔名不含 .part；dir 內沒有 .part
test('digest mismatch deletes the partial file and throws InstallerDigestMismatch', ...);
test('stream error mid-way deletes the partial file and throws InstallerDownloadNetwork', ...);
test('non-200 throws InstallerDownloadHttp(status) and leaves no file', ...);
test('missing digest throws InstallerDigestMissing without any request', ...);
test('unknown content length reports total 0', ...);
test('installerMatches is false for a tampered or missing file', ...);
test('launcher script quotes paths with spaces, CJK and apostrophes', ...);
// installerPath: r"C:\Users\O'Brien 王\AppData\Local\tw.reh\x\update\Setup-1.2.0.exe"
// expect: 含 "-FilePath 'C:\\Users\\O''Brien 王\\" ；含 "/LOG=\"" ；含 '/NORESTARTAPPLICATIONS' 與 '/NOCANCEL'；不含 '/LANG'
test('startLauncher runs hidden detached powershell with the script', ...);
// 以假的 ProcessStarter 擷取參數：executable == 'powershell.exe'、mode == ProcessStartMode.detached、args 最後一個 == script
```

- [ ] **Step 2: 跑測試確認失敗** `fvm flutter test test/services/windows_update_test.dart`
- [ ] **Step 3: 實作上述函式**；`downloadInstaller` 在 `release.download` 記 info（asset 名稱、bytes、total）與 warning（status、digest 不符）。
- [ ] **Step 4: 跑測試確認通過**
- [ ] **Step 5: Commit** `feat(update): add Windows installer download, verification and launcher`

---

### Task 5: `WindowsUpdateNotifier` 與平台中立的 facade

**Files:**
- Create: `lib/state/windows_update.dart`
- Modify: `lib/state/update_download.dart`（facade 加 Windows 分支）
- Test: `test/state/windows_update_test.dart`

**Interfaces:**
- Consumes：Task 3、Task 4 全部；`httpClientProvider`、`appVersionProvider`、`isAndroidProvider`、`gachaRepositoryProvider`
- Produces（`lib/state/windows_update.dart`）：
  - `final updateDirProvider = FutureProvider<Directory>(...)`：`<getApplicationCacheDirectory()>/update`（不存在時建立）
  - `final installLocationProvider = Provider<String? Function()>((ref) => () => readInstallLocation(WindowsInstaller.appId));`
  - `final isReleaseModeProvider = Provider<bool>((ref) => kReleaseMode);`
  - `final launcherStarterProvider = Provider<Future<void> Function(String script)>((ref) => startLauncher);`
  - `final appExitProvider = Provider<Future<void> Function()>((ref) => () => ServicesBinding.instance.exitApplication(AppExitType.required).then((_) {}));`
  - `final windowsInAppUpdateEligibleProvider = Provider<bool>`：`isReleaseMode && installLocation() != null`
  - `final windowsUpdateProgressProvider = NotifierProvider<..., UpdateDownloadProgress?>`
  - `class WindowsUpdateNotifier extends Notifier<UpdateDownloadPhase>`，`final windowsUpdateProvider`：
    - `Future<void> start(AppRelease release)`：只在 idle／failed 時動作；`release.installer == null` 或 `sha256 == null` → 直接 failed；否則 downloading → `downloadInstaller` → downloaded／failed（記住 `release` 供 install 使用）。
    - `Future<bool> adoptExisting(AppRelease release)`：`update` 資料夾有 `WindowsInstaller.fileName(release.version)` 且 `installerMatches` → 記住 release、state = downloaded、回 true。若同時有 `install.log`，以 warning 記錄其最後 20 行（前綴 `previous install did not complete`）後刪除。已是 downloaded 時直接回 true、不改 state。
    - `Future<void> cleanup({AppRelease? keep})`：刪除 `update` 資料夾內除了 `keep` 對應安裝檔以外的所有檔案（含 `.part`、舊版安裝檔、`install.log`）；`keep == null` 時全刪。
    - `Future<void> install()`：非 downloaded 或 `gachaRepositoryProvider` 的 `progress != null`（更新紀錄／擷取中）→ 不動作、記 log。重驗 `installerMatches`，不符 → 刪檔、failed。讀 `installLocation()`，為 null → failed。`buildLauncherScript(installerPath, logPath: '<update>/install.log', appExePath: '<installLocation>\<WindowsInstaller.exeName>')` → `launcherStarter(script)`（拋例外 → failed）→ `appExit()`。同一 process 內只會執行一次（旗標）。
- Modify（`lib/state/update_download.dart`）：
  - `final updateDownloadPhaseProvider = Provider<UpdateDownloadPhase>`：Android 讀 `playUpdateDownloadProvider`，其他讀 `windowsUpdateProvider`。
  - `updateDownloadProgressProvider` 加 Windows 分支讀 `windowsUpdateProgressProvider`。

- [ ] **Step 1: 寫失敗的測試**（`ProviderContainer` override：`updateDirProvider` 指向 temp dir、`httpClientProvider` 用 `MockClient.streaming`、`installLocationProvider`、`isReleaseModeProvider`、`launcherStarterProvider` 與 `appExitProvider` 記錄呼叫）

```dart
test('start downloads and ends downloaded; second start while downloading is ignored', ...);
// 同時呼叫 start 兩次 → MockClient 只收到 1 個請求；最終 state downloaded
test('start without digest goes straight to failed with no request', ...);
test('adoptExisting picks up a verified file and logs the previous install.log', ...);
test('adoptExisting ignores a tampered file', ...);
test('cleanup keeps only the latest installer and removes .part, old versions and install.log', ...);
// dir 內放 Setup-1.12.0.exe、Setup-1.13.0.exe.part、install.log；keep = 1.13.0 release 而該檔不存在 → 全刪
test('install re-verifies, starts the launcher once with the install-location exe, then exits', ...);
// installLocation = r'C:\Program Files\Genshin_Impact_Wish_Gacha_Analyzer\'；連按兩次 install
// expect: launcher 呼叫 1 次，script 含 r"-FilePath 'C:\Program Files\Genshin_Impact_Wish_Gacha_Analyzer\genshin_impact_wish_gacha_analyzer.exe'"
// expect: appExit 呼叫 1 次，且在 launcher 之後
test('install with a tampered file deletes it, fails, and never starts the launcher', ...);
test('install does nothing while a gacha update is in progress', ...);
test('updateDownloadPhaseProvider follows Play on Android and Windows notifier otherwise', ...);
test('eligible only in release mode with an install location', ...);
```

- [ ] **Step 2: 跑測試確認失敗** `fvm flutter test test/state/windows_update_test.dart`
- [ ] **Step 3: 實作**；`release.install` 記 info：tag、installer 名稱、installLocation 是否存在、launcher 啟動成功；失敗分支記 warning。
- [ ] **Step 4: 跑測試確認通過**，並跑 `test/state/play_update_download_test.dart`（Android 不受影響）。
- [ ] **Step 5: Commit** `feat(update): add Windows in-app update notifier`

---

### Task 6: 接上版本檢查、新版本對話框、SnackBar 與字串

**Files:**
- Modify: `lib/state/app_release.dart`（`ReleaseAvailable`、Windows 檢查流程）、`lib/widgets/dialogs/new_version_dialog.dart`、`lib/pages/app_shell.dart`（listener 改聽 `updateDownloadPhaseProvider`，依平台呼叫 install 與失敗 SnackBar）、`lib/l10n/app_*.arb` ×31
- Test: `test/state/app_release_test.dart`、`test/widgets/dialogs/new_version_dialog_test.dart`、`test/pages/app_shell_test.dart`

**Interfaces:**
- Consumes：Task 5 全部、Task 2 `SnackBarActionContent`
- Produces：
  - `ReleaseAvailable` 新增 `final bool inAppInstall;`（具名參數，預設 `false`；Android 不使用）
  - 新字串（template `app_zh.arb`，附 `@` description）：
    - `updateInstallRestartAction`：「安裝並重新啟動」
    - `updateInAppUnavailableWindows`：「目前無法在軟體內更新，請到 GitHub 下載新版本。」
    - `updateOpenGitHub`：「前往 GitHub」
  - `updateButtonDownload` 保留。

Windows 檢查流程（`AppReleaseNotifier.check` 非 Android 分支，在 `releases` 取得後）：
1. `releases.isEmpty` → `windowsUpdate.cleanup()`（全刪）後照舊。
2. 否則 `eligible = ref.read(windowsInAppUpdateEligibleProvider)`；eligible 時 `await cleanup(keep: releases.first)`，再 `if (await adoptExisting(releases.first)) { state = const ReleaseIdle(); return; }`（在 skip 判斷之前，與 Android `info.downloaded` 分支相同）。
3. 照舊處理 skip，最後 `state = ReleaseAvailable(releases, inAppInstall: eligible)`。
4. 版本檢查失敗時不動 `update` 資料夾、不 adopt。

UI：
- `NewVersionDialog`：`isAndroid || inAppInstall` → 主按鈕「更新」＋`Icons.system_update_alt`；Windows 且 `inAppInstall` 時按下呼叫 `windowsUpdateProvider.notifier.start(releases.first)`（已 downloaded 則 `install()`）；否則維持開 `releases.first.htmlUrl`。`NewVersionDialog` 新增建構子參數 `inAppInstall`（預設 `false`），`app_shell.dart:156` 傳入 `next.inAppInstall`。
- `app_shell.dart` listener：下載中／已下載／失敗三種 SnackBar 改聽 `updateDownloadPhaseProvider`。已下載：Android 按鈕 `updateRestartAction`→`playUpdateDownloadProvider.install()`；Windows 按鈕 `updateInstallRestartAction`→`windowsUpdateProvider.install()`。失敗：Android 維持；Windows 用 `updateInAppUnavailableWindows`＋`updateOpenGitHub`，開 `'${AppRepo.githubUrl}/releases/latest'`（與 release 頁相同，免把 release 傳進 listener）。

- [ ] **Step 1: 寫失敗的測試**

```dart
// app_release_test.dart（Windows：isAndroidProvider false，覆寫 windows_update 的 providers）
test('windows: eligible check sets inAppInstall true', ...);
test('windows: not eligible (debug or no install location) keeps inAppInstall false', ...);
test('windows: verified downloaded file shows no dialog and moves to downloaded, even if skipped', ...);
test('windows: release check failure does not adopt or clean the downloaded file', ...);
test('windows: up to date removes leftover installers', ...);

// new_version_dialog_test.dart
testWidgets('windows in-app: primary button is Update and starts the download', ...);
testWidgets('windows in-app: already downloaded + Update installs instead', ...);
// 既有 'windows: primary button still opens the GitHub page' 保留（inAppInstall 預設 false）

// app_shell_test.dart（Windows）
testWidgets('windows: downloaded shows a persistent Install and restart snackbar', ...);
testWidgets('windows: downloading shows progress from the Windows notifier', ...);
// 對 zh / en / ja / zh_Hans ×1.0、en / ja ×1.3、de ×1.3，Size(320, 640)：
testWidgets('windows: failure offers GitHub without overflow (<locale> x<scale>)', ...);
// 點 updateOpenGitHub → launcher.launched == ['https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/latest']
```

- [ ] **Step 2: 跑測試確認失敗**
- [ ] **Step 3: 實作流程與 UI**；三個新字串翻好 31 語（各語官方用語，省略號 ASCII），`fvm flutter gen-l10n`。
- [ ] **Step 4: 跑測試確認通過**，並 `fvm flutter test` 全綠（含 Android 既有測試）。
- [ ] **Step 5: Commit** `feat(update): download and install Windows updates in the app`

---

### Task 7: 實機端對端驗證（release 版）

**Files:** 不改程式；`pubspec.yaml` 的版本只在本機暫時改、**不 commit**。

- [ ] **Step 1:** 暫改 `pubspec.yaml` `version:` 為 `1.10.0+<原 build number>`，執行 `.\scripts\build_installer\build_release.ps1`，安裝產出的 `build\installer\Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.10.0.exe`；`git checkout pubspec.yaml` 還原。
- [ ] **Step 2:** 開軟體 → 新版本對話框按「更新」→ 進度 SnackBar → 「新版本已下載完成／安裝並重新啟動」。確認 `%LOCALAPPDATA%\tw.reh\genshin_impact_wish_gacha_analyzer\update\` 有 `...-Setup-1.11.0.exe`。
- [ ] **Step 3:** 關掉軟體再開 → 不重新下載、直接出現「新版本已下載完成」。
- [ ] **Step 4:** 按「安裝並重新啟動」→ UAC 按「否」→ 舊版自動開回並再出現提示；`update\install.log` 的內容有被寫進 app log（`previous install did not complete`）。
- [ ] **Step 5:** 竄改安裝檔（附加一個位元組）後按「安裝並重新啟動」→ 失敗 SnackBar「前往 GitHub」，檔案被刪。重開讓它重新下載。
- [ ] **Step 6:** 按「安裝並重新啟動」→ UAC「是」→ 小進度視窗、沒有「取消」、沒有任何主控台視窗閃現 → 新版 1.11.0 自動開啟。工作管理員「詳細資料」→ 新程序的「已提升權限」欄為「否」。重開後 `update\` 已清空。
- [ ] **Step 7:** 把安裝資料夾整個複製到桌面，執行複製的那份（版本仍為舊版時重做 Step 1 的安裝）並更新 → 新版從 `C:\Program Files\...` 開啟、不循環。
- [ ] **Step 8:** `flutter run`（debug）→ 新版本對話框仍是「前往下載」。
- [ ] **Step 9:** 把結果（含遇到的問題與修正）記在 PR 描述；修正若有程式變動，依 Global Constraints 跑完檢查後 commit。

---

### Task 8: 自鳴潮專案移植到原神專案（本專案的實作方式）

**Files（本 repo，分支 `feat/windows-in-app-update`；來源為鳴潮 repo `wuthering_waves_convene_gacha_analyzer` 同名分支的最終狀態）：**
- 對應 Task 1～6 的所有檔案（同路徑），外加 `scripts/build_installer/installer.iss`
- 複製本 spec 與 plan 到該 repo 的 `docs/superpowers/specs/`、`docs/superpowers/plans/`（內容中鳴潮專屬值改成原神值）

**原神專屬值：**
- `WindowsInstaller.appId`：從該 repo `installer.iss` 的 `MyAppId` 抄
- `WindowsInstaller.exeName`：`genshin_impact_wish_gacha_analyzer.exe`（以該 repo `MyAppExeName` 為準）
- `WindowsInstaller.fileName`：`Genshin_Impact_Wish_Gacha_Analyzer-Setup-$version.exe`
- 下載資料夾：`%LOCALAPPDATA%\tw.reh\genshin_impact_wish_gacha_analyzer\update\`
- Task 6 測試中的 GitHub 網址改成該 repo 的 `AppRepo.githubUrl`

- [ ] **Step 1:** 依 Task 1～6 的順序與測試逐一移植，每個 Task 一個 commit（訊息相同）。注意該 repo `app_release_checker.dart` 的排序寫法與鳴潮不同，只改需要的部分。
- [ ] **Step 2:** `installer.iss` 的 `[Setup]` 加上 `CloseApplications=yes`（附中文註解說明：升級時以 Restart Manager 關閉執行中的主程式），commit `build(installer): close running app before upgrading`。
- [ ] **Step 3:** `InitializeSetup` 的舊 Electron 版 `MsgBox(MB_YESNO)` 是一般 `MsgBox`，不受 `/SUPPRESSMSGBOXES` 影響（只有 `SuppressibleMsgBox` 會被略過），舊 Electron 版仍在時靜默安裝會跳出詢問；不修改，在 PR 描述註明，實機驗證時確認。
- [ ] **Step 4:** 依 Task 7 做原神的實機驗證，另加：先在軟體內完成一次擷取（系統代理被設定又還原），再走軟體內更新，確認更新後 Windows 的 Proxy 設定沒有殘留（設定 → 網路 → Proxy「使用 Proxy 伺服器」為關閉）。
- [ ] **Step 5:** 兩個 repo 都只停在本機分支，不 push；回報給使用者決定是否開 PR。

---

## 實機測試後追加（2026-12-07）

第一輪 Task 7 實測回饋（spec「實機測試後的修正」）追加兩個任務，在 Task 7 第二輪實測前完成：

- **Task 6b**：安裝啟動不閃主控台（kernel32 `CreateProcessW` + `CREATE_NO_WINDOW` 直接啟動 PowerShell，不經 `cmd.exe`）、按下後先 `windowManager.hide()` 再收尾結束。
- **Task 6c**：「下載中」「已下載完成」改為 app shell 底部狀態列（佔版面高度、不遮內容，兩平台），文字加版本號（新字串 `updateDownloadingVersionMessage`、`updateDownloadedVersionMessage`，31 語；tag 未知時沿用舊字串）。

兩者完整需求見執行工作區的 task brief（由 controller 依 spec 撰寫）。
