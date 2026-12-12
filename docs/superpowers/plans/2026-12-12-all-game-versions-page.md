# 所有遊戲版本頁 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增 `/games` 頁，列出所有遊戲版本（含自己）的 GitHub／Windows／Google Play 連結與本機安裝狀態，已安裝的可直接開啟；入口為點 App 名稱那一塊，設定「關於」改成一顆入口按鈕。

**Architecture:** 一份寫死的 `kGameVersions` 清單（`lib/data/game_versions.dart`）驅動全部畫面；`SisterApps` 服務封裝兩平台的「是否已安裝／開啟」（Android 走新的 Kotlin `SisterAppsChannel`＋白名單，Windows 走既有 `readInstallLocation`＋detached `Process.start`）；`gameInstalledProvider` 提供安裝狀態，頁面回到前景時 invalidate 重查。先在本專案完成並實機驗證，再原樣移植到原神專案。

**Tech Stack:** Flutter 3.50（fvm）、material_ui、Riverpod 3、go_router、font_awesome_flutter、Kotlin MethodChannel、dart:ffi（既有 `readInstallLocation`）。

**Spec:** `docs/superpowers/specs/2026-12-12-all-game-versions-page-design.md`

> 本計畫在鳴潮專案撰寫並執行後原樣複製過來；本專案對應 Task 7（移植），檔案路徑與套件名稱以原神專案為準。（版面稿：<https://claude.ai/artifact/SXgqkyugv91C8hUzivcdAi>）

## Global Constraints

- 清單順序固定：鳴潮、原神；兩個專案內容一致（含自己）。自己＝`githubUrl == AppRepo.githubUrl` 的那筆。
- 每個版本固定顯示三個連結：GitHub、Windows（`<githubUrl>/releases/latest`）、Google Play（`https://play.google.com/store/apps/details?id=<package>`），不因平台或安裝狀態隱藏；一律用既有 `openExternalUrl` 開。
- 套件名稱：`tw.reh.wuwa.gacha`、`tw.reh.genshin.gacha`。Windows AppId／exe：鳴潮 `{27F3CD23-7E15-4570-8EBB-79D2801C9C85}`／`wuthering_waves_convene_gacha_analyzer.exe`；原神 `{50C50DF7-CB14-4D51-9618-0E5116DDA065}`／`genshin_impact_wish_gacha_analyzer.exe`。
- 原生「是否已安裝／開啟」只接受清單內的套件或 AppId（Kotlin 白名單、Dart 端只收 `GameVersion`）；不用 `QUERY_ALL_PACKAGES`；既有 `launchGame` 不動。
- 新增／改字串 31 語全翻；UI 指 Android 機器寫「裝置」；省略號用 ASCII `...`；App 名稱取各語 ARB 既有 `appName` 譯名（另一個專案的 `appName` 照抄）。
- log 用 `Logger('app.gameVersions')`，英文訊息，帶 package／appId。
- 新 dialog 不需要；提示用 `SnackBar`（與設定頁 `_showSnack` 同款）。
- 每個宣告都要一行 `///` dartdoc；預設不寫實作註解。
- 手機直向（`phoneOrientationOf(context) == PhoneOrientation.portrait`）的「開啟」為卡片底部整列、高 48dp；其餘（桌機、平板、手機橫向）在名稱列右側。
- 提交前：`fvm dart format lib/ test/`、`fvm flutter analyze`（No issues found!）、`fvm flutter test`（All tests passed!）；結束碼另外確認，不用 `| tail`。不主動 push。

## Review Focus

1. 登錄檔有 `InstallLocation` 但 exe 已不存在（手動刪資料夾）→ 應顯示「未安裝」，不是「已安裝」後開啟失敗。（Task 2 測試）
2. `InstallLocation` 沒有結尾 `\` → 仍能組出正確 exe 路徑。（Task 2 測試）
3. 偵測完到按下「開啟」之間被解除安裝 → 顯示「無法開啟」提示並重新偵測，狀態變「未安裝」。（Task 3 測試）
4. 最長名稱（英文 `Genshin Impact Wish Gacha Analyzer`）＋字級 1.3 在 320dp 直向、640×360 橫向 → 不溢出，連結自動換行。（Task 3 測試）
5. 回到前景重新偵測時，標籤保留舊值不閃成「未安裝」；離開頁面後偵測才完成不報錯。（Task 3 測試）

---

### Task 1: 遊戲版本清單＋字串

**Files:**
- Create: `lib/data/game_versions.dart`
- Create: `assets/game_versions/wuwa.png`、`assets/game_versions/genshin.png`（各含 `2.0x/`、`3.0x/`；從兩專案 `assets/icons/app_icon.png` 及其 2.0x／3.0x 複製）
- Modify: `pubspec.yaml`（assets 加 `- assets/game_versions/`）
- Modify: `lib/l10n/app_*.arb` ×31
- Test: `test/data/game_versions_test.dart`

**Interfaces:**
- Produces:
  - `enum GameVersionId { wuwa, genshin }`
  - `class GameVersion { const GameVersion({required id, required name, required githubUrl, required playPackage, required windowsAppId, required windowsExeName, required iconAsset}); final GameVersionId id; final String Function(AppLocalizations) name; final String githubUrl; final String playPackage; final String windowsAppId; final String windowsExeName; final String iconAsset; Uri get playUri; Uri get windowsDownloadUri; Uri get githubUri; }`
  - `const List<GameVersion> kGameVersions`（鳴潮、原神）
  - `GameVersion get currentGameVersion`、`List<GameVersion> get otherGameVersions`
  - ARB keys：`gameNameWuwa`、`gameNameGenshin`、`gameVersionsTitle`、`gameVersionsSubtitle`、`gameVersionsCurrent`、`gameVersionsInUse`、`gameVersionsOthers`、`gameVersionsDeviceNote`、`gameVersionsInstalled`、`gameVersionsNotInstalled`、`gameVersionsOpen`、`gameVersionsOpenFailed`、`gameVersionsSettingsHint`、`gameVersionsFuture`

- [ ] **Step 1: 寫失敗測試** `test/data/game_versions_test.dart`

```dart
test('current version is this app', () {
  expect(currentGameVersion.githubUrl, AppRepo.githubUrl);
  expect(currentGameVersion.windowsAppId, WindowsInstaller.appId);
  expect(currentGameVersion.windowsExeName, WindowsInstaller.exeName);
  expect(currentGameVersion.playPackage, 'tw.reh.wuwa.gacha');
});
test('list order and others exclude self', () {
  expect(kGameVersions.map((v) => v.id), [GameVersionId.wuwa, GameVersionId.genshin]);
  expect(otherGameVersions, isNot(contains(currentGameVersion)));
  expect(otherGameVersions.length, kGameVersions.length - 1);
});
test('derived links', () {
  final g = kGameVersions[1];
  expect(g.playUri.toString(), 'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha');
  expect(g.windowsDownloadUri.toString(), 'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/latest');
});
test('icons are bundled', () async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final v in kGameVersions) {
    expect((await rootBundle.load(v.iconAsset)).lengthInBytes, greaterThan(0));
  }
});
```

- [ ] **Step 2:** `fvm flutter test test/data/game_versions_test.dart` → FAIL（檔案不存在）。
- [ ] **Step 3: 實作** `lib/data/game_versions.dart`。`name` 用 top-level function tear-off（`(l) => l.gameNameWuwa` 不能 const）。圖示路徑 `assets/game_versions/<wuwa|genshin>.png`。
- [ ] **Step 4: 補 ARB（31 語）**。zh（範本 `app_zh.arb`，附 `@` 說明）文字：
  - `gameNameWuwa`＝各語本專案 `appName`；`gameNameGenshin`＝原神專案同語 `appName`（逐語照抄 `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer\lib\l10n\app_*.arb`）
  - `gameVersionsTitle`「所有遊戲版本」／`gameVersionsSubtitle`「同一位開發者製作的各遊戲卡池分析工具，資料各自獨立。」
  - `gameVersionsCurrent`「目前使用中」／`gameVersionsInUse`「使用中」／`gameVersionsOthers`「其他版本」／`gameVersionsDeviceNote`「安裝狀態以這台裝置為準」
  - `gameVersionsInstalled`「已安裝」／`gameVersionsNotInstalled`「未安裝」／`gameVersionsOpen`「開啟」／`gameVersionsOpenFailed`「無法開啟，可能已被解除安裝。」
  - `gameVersionsSettingsHint`「查看我們開發的其他遊戲版本，可下載或直接開啟。」
  - `gameVersionsFuture`＝把既有 `settingsOtherGamesFuture` 各語值改名搬過來（舊 key 在 Task 5 刪）
- [ ] **Step 5:** `fvm flutter gen-l10n` 後跑 Step 2 指令 → PASS。
- [ ] **Step 6: Commit** `feat(game-versions): add the game version list and strings`

### Task 2: 安裝偵測與開啟（SisterApps＋Android 通道）

**Files:**
- Create: `lib/services/sister_apps.dart`、`lib/state/game_versions.dart`
- Create: `android/app/src/main/kotlin/tw/reh/wuwa/gacha/SisterAppsChannel.kt`
- Modify: `android/app/src/main/kotlin/tw/reh/wuwa/gacha/MainActivity.kt`（註冊／detach，同 `AppPrefsChannel`）
- Modify: `android/app/src/main/AndroidManifest.xml`（`<queries>` 加 `<package android:name="tw.reh.genshin.gacha"/>`，附一行說明）
- Test: `test/services/sister_apps_test.dart`

**Interfaces:**
- Consumes: `GameVersion`（Task 1）、`readInstallLocation(String appId)`（`lib/services/windows_update.dart`）
- Produces:
  - `class SisterApps { SisterApps({required bool isAndroid, String? Function(String appId) readInstallLocation = readInstallLocation, bool Function(String path) fileExists = _fileExists, Future<void> Function(String exePath) startDetached = _startDetached}); Future<bool> isInstalled(GameVersion v); Future<bool> open(GameVersion v); static const channelName = 'tw.reh.wuwa.gacha/sister_apps'; }`
  - `final sisterAppsProvider = Provider<SisterApps>(...)`（以 `isAndroidProvider` 建）
  - `final gameInstalledProvider = FutureProvider.autoDispose.family<bool, GameVersion>(...)`
  - Kotlin 通道方法：`isInstalled({package}) -> Boolean`、`launch({package}) -> Boolean`

- [ ] **Step 1: 寫失敗測試**（Windows 以注入函式、Android 以 `setMockMethodCallHandler` 測）

```dart
// Windows
test('installed when registry has location and exe exists', ...)       // loc 'C:\\A\\' + exists → true，檢查路徑 == 'C:\\A\\genshin_impact_wish_gacha_analyzer.exe'
test('location without trailing backslash still joins', ...)            // loc 'C:\\A' → 路徑 'C:\\A\\genshin_...exe'
test('not installed when exe is missing', ...)                          // exists false → false
test('not installed when registry has no entry', ...)                   // loc null → false
test('open starts the exe detached and returns true', ...)              // startDetached 收到正確路徑
test('open returns false when not installed and starts nothing', ...)
test('open returns false when starting throws', ...)                    // startDetached 拋 ProcessException → false
// Android
test('android asks the channel with the play package', ...)             // method 'isInstalled'，args {'package': 'tw.reh.genshin.gacha'}
test('android channel error counts as not installed', ...)              // PlatformException → false
test('android open calls launch', ...)                                  // method 'launch' 回 true → true
```

- [ ] **Step 2:** `fvm flutter test test/services/sister_apps_test.dart` → FAIL。
- [ ] **Step 3: 實作 `SisterApps`**。exe 路徑：`loc.endsWith('\\') ? '$loc$exe' : '$loc\\$exe'`。`_startDetached`＝`Process.start(exePath, const [], mode: ProcessStartMode.detached, workingDirectory: <exe 所在資料夾>)`。所有失敗吞掉回 false 並 `warning('... appId=... ', e, st)`；偵測結果 `info('install check appId=/package= installed=')`、開啟 `info('open ... ok')`。
- [ ] **Step 4: 實作 provider**：`gameInstalledProvider` 呼叫 `ref.watch(sisterAppsProvider).isInstalled(v)`。
- [ ] **Step 5: 實作 Kotlin `SisterAppsChannel`**：`companion object { const val CHANNEL = "tw.reh.wuwa.gacha/sister_apps"; private val ALLOWED = setOf("tw.reh.wuwa.gacha", "tw.reh.genshin.gacha") }`；不在白名單→回 false；`getLaunchIntentForPackage` 為 null→false；`launch` 加 `FLAG_ACTIVITY_NEW_TASK` 後 `startActivity`，`ActivityNotFoundException`→false。
- [ ] **Step 6:** Step 2 指令 → PASS；`fvm flutter build apk --debug` 成功（Kotlin 編得過）。
- [ ] **Step 7: Commit** `feat(game-versions): detect and open installed sibling apps`

### Task 3: 所有遊戲版本頁

**Files:**
- Create: `lib/pages/game_versions_page.dart`
- Modify: `lib/routing/app_router.dart`（`GoRoute(path: '/games', pageBuilder: (_, _) => _fade(const GameVersionsPage()))`）
- Test: `test/pages/game_versions_page_test.dart`

**Interfaces:**
- Consumes: `kGameVersions`／`currentGameVersion`／`otherGameVersions`（Task 1）、`sisterAppsProvider`／`gameInstalledProvider`（Task 2）、`appVersionProvider`、`openExternalUrl`、`PageHeader`、`isCompactLayout`、`phoneOrientationOf`
- Produces: `class GameVersionsPage extends ConsumerStatefulWidget`；widget keys `ValueKey('gameVersions.open.<id.name>')`、`ValueKey('gameVersions.card.<id.name>')`

版面照 spec「畫面」段：`SingleChildScrollView`＋`pagePaddingOf`＋`maxWidth: 760`；`PageHeader(title, subtitle, icon: Icons.swap_horiz)`；「目前使用中」卡（金色細框＝`tokens.accentPrimary` 1px、`surfaceCardHigh` 底、「● 使用中 v版本」、無開啟）；「其他版本」小標與 `gameVersionsDeviceNote` 用 `Wrap`；其他卡（`surfaceCard` 底＋`borderSubtle` 框、狀態標籤、開啟）；頁尾 `gameVersionsFuture`。連結按鈕＝`OutlinedButton.icon`（`FontAwesomeIcons.github`／`windows`／`googlePlay`＋文字＋`Icons.north_east` 14dp）放 `Wrap`。狀態標籤用 `ref.watch(gameInstalledProvider(v)).value`：`null` 不顯示；`true`＝`stateSuccess`「✓ 已安裝」；`false`＝`textMuted`「未安裝」。`initState` 建 `AppLifecycleListener(onResume: () => for v in otherGameVersions ref.invalidate(gameInstalledProvider(v)))`。開啟失敗：`SnackBar(gameVersionsOpenFailed)`＋invalidate 該筆。

- [ ] **Step 1: 寫失敗測試**（override `sisterAppsProvider` 為可控替身、`appVersionProvider`、用 `test/helpers/fake_url_launcher.dart` 收網址）

```dart
testWidgets('current app is on top with in-use chip and no open button', ...)   // 第一張卡含 'Wuthering Waves...'＋'In use'；find.byKey(open.wuwa) findsNothing
testWidgets('installed sibling shows installed chip and open button', ...)
testWidgets('not installed sibling shows chip and no open button', ...)
testWidgets('no chip while detection is pending', ...)                          // 替身回未完成的 Completer → 'Installed'/'Not installed' 都 findsNothing
testWidgets('every card shows three links with the right urls', ...)            // 點 GitHub/Windows/Google Play，fake launcher 收到 githubUri/windowsDownloadUri/playUri
testWidgets('open failure shows a snackbar and re-detects', ...)                // open 回 false → 'Couldn't open...' 出現；替身 isInstalled 改回 false 後顯示 'Not installed'
testWidgets('resume re-detects without flashing not installed', ...)            // 第二次偵測卡在 Completer 時仍顯示 'Installed'；完成 false 後變 'Not installed'
testWidgets('phone portrait puts open as a full-width 48dp bottom button', ...) // 390x844、compact：按鈕寬≈卡片內寬、高 48、位於連結下方
testWidgets('desktop and phone landscape put open at the header right', ...)    // 1280x800 與 844x390：按鈕 top 與名稱同列
testWidgets('no overflow at 320dp portrait and 640x360 landscape with 1.3x text', ...) // tester.takeException() isNull
```

- [ ] **Step 2:** `fvm flutter test test/pages/game_versions_page_test.dart` → FAIL。
- [ ] **Step 3: 實作頁面與路由**。
- [ ] **Step 4:** Step 2 指令 → PASS。
- [ ] **Step 5: Commit** `feat(game-versions): add the all game versions page`

### Task 4: 入口（標題列、抽屜頂部、側欄選取）

**Files:**
- Modify: `lib/pages/app_shell.dart`
- Test: `test/pages/app_shell_test.dart`

**Interfaces:**
- Consumes: `/games` 路由（Task 3）、`gameVersionsTitle`
- Produces: keys `ValueKey('shell.gameVersionsEntry')`（標題列）、`ValueKey('shell.drawerGameVersionsEntry')`（抽屜頂部）

做法：
- 非 compact：AppBar `title` 的「圖示＋名稱 v版本」Row 包成可點按鈕（`InkWell`＋圓角，`Tooltip`／`Semantics(button: true, label: gameVersionsTitle)`），尾端加 `Icon(Icons.swap_horiz, size: 18)`；`location == '/games'` 時金色淡底（`tokens.accentPrimary` 12% 不透明）＋1px 細框。保留原本 `Flexible`＋ellipsis，窄視窗不擠爆 `UidIndicator`。
- compact：`_DrawerHeader` 加 `onTap`，整塊 `InkWell`，右側 `Icons.swap_horiz`；點了先 `closeDrawer` 再 `context.go('/games')`（與 `_Rail.onNavigate` 同順序）。
- `_resolveRailSelection`：`path == '/games'` 回 `_RailSelection.none`。

- [ ] **Step 1: 寫失敗測試**

```dart
testWidgets('desktop: tapping the app name opens /games and highlights it', ...)   // 1280x800，點 shell.gameVersionsEntry → location '/games'；側欄無選取（綜合未選）
testWidgets('desktop: entry has tooltip and button semantics', ...)
testWidgets('phone: tapping the drawer header closes the drawer and opens /games', ...)
testWidgets('rail selects nothing on /games', ...)
testWidgets('narrow desktop 640 wide: title entry does not overflow with a long uid label', ...)
```

- [ ] **Step 2:** `fvm flutter test test/pages/app_shell_test.dart` → 新測試 FAIL。
- [ ] **Step 3: 實作**。
- [ ] **Step 4:** Step 2 指令 → 全部 PASS。
- [ ] **Step 5: Commit** `feat(game-versions): open the page from the app name`

### Task 5: 設定「關於」改成入口按鈕並移除舊清單

**Files:**
- Modify: `lib/pages/settings_page.dart`（`_AboutContent` 的 `const OtherGameVersions()` 換成分隔線＋`OutlinedButton.icon(key: ValueKey('settings.gameVersionsButton'), icon: Icons.swap_horiz, label: gameVersionsTitle, onPressed: () => context.go('/games'))`＋一行 `gameVersionsSettingsHint`（`bodySmall`、`textMuted`））
- Delete: `lib/widgets/other_game_versions.dart`、`lib/data/related_projects.dart`、`test/widgets/other_game_versions_test.dart`
- Modify: `lib/l10n/app_*.arb` ×31（刪 `settingsOtherGamesTitle`、`settingsOtherGamesGenshin`、`settingsOtherGamesFuture`）
- Test: Create `test/pages/settings_about_game_versions_test.dart`（照 `test/pages/settings_about_rate_button_test.dart` 的包裝方式）

- [ ] **Step 1: 寫失敗測試**：`settings about shows the game versions button and navigates to /games`（點 `settings.gameVersionsButton` → location `/games`；舊字串 `Versions for Other Games` findsNothing）。
- [ ] **Step 2:** `fvm flutter test test/pages/settings_about_game_versions_test.dart` → FAIL。
- [ ] **Step 3: 實作並刪檔、刪 ARB key、`fvm flutter gen-l10n`**；`rg "RelatedProjects|OtherGameVersions|settingsOtherGames" lib test` 須無結果（`lib/l10n/generated` 重新產生後也不應有）。
- [ ] **Step 4:** Step 2 指令 → PASS。
- [ ] **Step 5: 全套檢查**：format（0 changed）／analyze（No issues found!）／test（All tests passed!），結束碼皆 0。
- [ ] **Step 6: Commit** `feat(game-versions): replace the about page game list with the page entry`

### Task 6: 本專案實機驗證

沒有程式碼產出；任何一項不過就回到對應 Task 修。開始前依 memory 規則備份兩個 App 的 `shared_preferences.json` 與安裝版本，結束後逐項還原。

- [ ] **Windows（release 版，`scripts/build_installer/build_release.ps1` 或手動帶 CL 旗標建置）**：
  - 寬視窗與 640～800 寬：標題列入口可點、選取樣式、不擠爆；`/games` 版面與畫布稿一致。
  - 已安裝原神版：顯示「已安裝」，按「開啟」啟動原神版；原神版已在執行時再按 → 原視窗到前景，不多開。
  - 未安裝狀態（暫時把原神版移除或在無安裝的帳號測）→「未安裝」、無開啟鈕。
  - **確認 `resumed`**：停在 `/games`，切到別的視窗再切回，看 log 是否有重新偵測的 `install check` 行；裝／移除原神版後切回能更新狀態。不觸發就改聽視窗取得焦點事件（`window_manager` 的 `onWindowFocus`）並補測試。
- [ ] **Android（release 版，模擬器或實機；`adb install --user 0`）**：手機直向／橫向、8 吋平板直向／橫向、大字級：入口（抽屜頂部）、整列開啟按鈕、連結換行；安裝原神版 release／Play 版前後的狀態；從 Play 裝完回來自動更新狀態；按「開啟」切到原神版；三個連結各自開對地方（Play 連結交給 Play 商店）。
- [ ] **Commit**（若有修正）。

### Task 7: 移植到原神專案

**Files:**（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`，從最新 master 開 `feat/all-game-versions-page`）
- 同 Task 1～5 的檔案，套件路徑改 `genshin_impact_wish_gacha_analyzer`、Kotlin package 改 `tw.reh.genshin.gacha`、通道 `tw.reh.genshin.gacha/sister_apps`、manifest `<queries>` 加 `tw.reh.wuwa.gacha`。
- `kGameVersions` 內容與本專案完全相同（順序仍是鳴潮、原神）；`currentGameVersion` 測試改期望原神的值。
- 複製 spec 與本計畫到原神專案 `docs/superpowers/`，「適用」行註明從鳴潮專案原樣複製。

- [ ] **Step 1:** 依 Task 1～5 順序移植，每個 Task 的測試先紅後綠、各自 commit（訊息同本專案）。原神專案的 `app_shell.dart`／`settings_page.dart` 若結構不同，照同樣行為改，不硬搬程式碼。
- [ ] **Step 2: 全套檢查**（同 Task 5 Step 5）。
- [ ] **Step 3: 實機驗證**：同 Task 6，兩個 App 互相偵測／開啟（Windows 兩個 release 版都裝；Android 兩個 release 都裝）。
- [ ] **Step 4:** 驗證完回報，等使用者決定分支處理方式（不主動 push）。
