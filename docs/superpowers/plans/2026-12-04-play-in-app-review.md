# Google Play 應用程式內評分 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Android 版在使用者關掉「更新喚取紀錄成功」的完成對話框時，若符合門檻就請求 Play 評分視窗；設定頁「關於」區塊另外提供一顆獨立一行的「到 Google Play 評分」按鈕。鳴潮版與原神版做法相同。

**Architecture:** `lib/services/play_review.dart` 放可替換的 `ReviewGateway`（包住 `in_app_review` 與 `PackageInfo.installTime`），以及純函式 `shouldRequestReview`。`lib/state/review_prompt.dart` 的 `ReviewPrompt` 負責計次、讀寫 SharedPreferences、判斷並請求。`app_shell.dart` 在更新完成對話框關閉時（progress 從 `UpdateCompleted` 變成 null）呼叫它。為了區分「更新喚取紀錄」和其他也會產生 `UpdateCompleted` 的流程，`UpdateCompleted` 新增 `fromRecordUpdate` 旗標。

**Tech Stack:** Flutter（FVM）、Riverpod 3、`in_app_review`（最新版）、`package_info_plus` 9.0.1（`PackageInfo.installTime`）、`shared_preferences`。

**Spec:** `docs/superpowers/specs/2026-12-04-play-in-app-review-design.md`（已核准；原神版 repo 有同一份）

## Global Constraints

- 只限 Android：`isAndroidProvider` 為 false 時不計次、不請求，設定頁也不顯示按鈕。Windows 行為完全不變。
- 門檻常數：成功次數 ≥ `2`；安裝滿 `Duration(days: 3)`；距離上次請求滿 `Duration(days: 90)`，從沒請求過的人視為已符合；`installTime` 為 null 時視為不符合。
- 「成功」＝`done.fromRecordUpdate && done.failedBanners.isEmpty`。
- SharedPreferences key：`pref.reviewSuccessCount`（int）、`pref.reviewLastRequestAt`（int，UTC millisecondsSinceEpoch）。不放進 `AppSettings`，也不進雲端同步。
- 只要呼叫了 `requestReview()` 就寫入 `pref.reviewLastRequestAt`，而且要在呼叫之前寫；`isAvailable()` 為 false 時不寫，下次成功更新再試。
- 有其他對話框開著（`_releaseDialogOpen`）時照樣計次，但這次不請求。
- 按鈕：key `settings.rateOnPlayButton`、`OutlinedButton.icon`、`Icon(Icons.star_outline, size: 18)`；放在版本／按鈕那個 `SizedBox(width: double.infinity, child: Wrap(...))` 的**下面、獨立一行**，對齊起始端（`AlignmentDirectional.centerStart`），任何寬度都一樣；按下去呼叫 `openStoreListing()`。
- ARB key `aboutRateOnPlay`，放在每個 ARB 的 `aboutViewReleaseNotes` 下一行，31 語全翻（下表）。
- Log：`Logger('app.review')`，訊息用英文，帶足 context，例如 `review skipped: count=1 installAgeDays=5 sinceLastDays=null`、`review requested count=2`、`review unavailable`、`store listing open failed`。例外一律用 `warning('...', e, st)` 傳入。
- 專案規則：所有宣告寫一行 `///` 繁中 dartdoc；`//` 只寫不明顯的原因；指令一律用 `fvm`；commit 前依序跑 `fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`），**先確認結束碼是 0 再另外下 commit**，不要用管線串接；commit 用英文 conventional commits，結尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`；不 push。

### `aboutRateOnPlay` 翻譯

| ARB | 字串 | ARB | 字串 |
|---|---|---|---|
| af | Gradeer op Google Play | it | Valuta su Google Play |
| ar | قيّم التطبيق على Google Play | ja | Google Play で評価 |
| ca | Valora a Google Play | ko | Google Play에서 평가하기 |
| cs | Ohodnotit na Google Play | nl | Beoordelen op Google Play |
| da | Bedøm på Google Play | no | Vurder på Google Play |
| de | Bei Google Play bewerten | pl | Oceń w Google Play |
| el | Αξιολόγηση στο Google Play | pt | Avaliar no Google Play |
| en | Rate on Google Play | pt_BR | Avaliar no Google Play |
| es | Valorar en Google Play | ro | Evaluează pe Google Play |
| fi | Arvioi Google Playssa | ru | Оценить в Google Play |
| fr | Noter sur Google Play | sr | Оцени на Google Play |
| he | דרגו ב-Google Play | sv | Betygsätt på Google Play |
| hu | Értékelés a Google Playen | th | ให้คะแนนบน Google Play |
| tr | Google Play'de değerlendir | uk | Оцінити в Google Play |
| vi | Đánh giá trên Google Play | zh | 到 Google Play 評分 |
| zh_Hans | 去 Google Play 评分 | | |

## Review Focus

- 重抓物品圖片／更新物品資料／匯入／雲端同步補圖產生的 `UpdateCompleted` 不能被計次，否則沒更新過紀錄的人也會被請求評分。（Task 1、3 測試：預設 `fromRecordUpdate == false`，計次只認旗標）
- 剛好卡在邊界的時間：安裝 3 天整、距上次請求 90 天整都要算「符合」；少 1 分鐘就不符合。（Task 2 測試）
- 非 Play 安裝（側載、debug 版）時 `isAvailable()` 為 false，或 `requestReview()` 拋出例外：不能讓更新流程或對話框關閉出錯，也不能把 `lastRequestAt` 記成已請求。（Task 3 測試）
- 新版本通知等對話框還開著時，評分視窗不應該疊上去，但這次仍要計次。（Task 3 測試）
- 手機直向 360dp 寬時，評分按鈕必須在「檢查更新」按鈕的下方，而且不會溢出。（Task 4 測試）

---

## 鳴潮版（`E:\IdeaProjects\wuthering-waves-convene-gacha-analyzer`）

### Task 0: Commit 規格與計畫

- [ ] **Step 1:** 跑 `fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test`，三個都要通過。
- [ ] **Step 2:** Commit

```bash
git add docs/superpowers/specs/2026-12-04-play-in-app-review-design.md docs/superpowers/plans/2026-12-04-play-in-app-review.md
git commit -m "docs: add Play in-app review design and plan"
```

### Task 1: `UpdateCompleted.fromRecordUpdate`

**Files:**
- Modify: `lib/state/update_progress.dart`（`UpdateCompleted`）
- Modify: `lib/state/gacha_repository.dart:1069`（`_fetchAllBanners` 結尾的 `UpdateCompleted(...)`）
- Test: `test/state/gacha_repository_update_test.dart`

**Interfaces:**
- Produces: `UpdateCompleted({..., this.fromRecordUpdate = false})`；`final bool fromRecordUpdate;`（dartdoc：是否來自「更新喚取紀錄」流程；匯入、更新物品資料、重抓圖片等流程為 false）

- [ ] **Step 1: 寫失敗測試**：在 `'happy path: 12 pools fetched, stored, UpdateCompleted'` 的既有斷言後面加 `expect((progress as UpdateCompleted).fromRecordUpdate, isTrue);`。另外新增 `test('UpdateCompleted.fromRecordUpdate defaults to false', ...)`：用 `UpdateCompleted(totalNewRecords: 0, failedBanners: const [], updatedAt: DateTime.utc(2026), itemImagesDownloaded: 0)` 建立，斷言 `fromRecordUpdate` 為 false。
- [ ] **Step 2:** `fvm flutter test test/state/gacha_repository_update_test.dart` → 編譯失敗（欄位不存在）。
- [ ] **Step 3:** 加欄位；只在 `gacha_repository.dart:1069` 那一處傳入 `fromRecordUpdate: true`。
- [ ] **Step 4:** 同一個指令 → PASS。
- [ ] **Step 5:** 跑三項提交前檢查後 commit：`feat(update): mark completions from record updates`

### Task 2: `ReviewGateway` 與門檻判斷

**Files:**
- Modify: `pubspec.yaml`（`fvm flutter pub add in_app_review`）
- Create: `lib/services/play_review.dart`
- Test: `test/services/play_review_test.dart`

**Interfaces:**
- Produces:
  - `const kReviewMinSuccessCount = 2;`、`const kReviewMinInstallAge = Duration(days: 3);`、`const kReviewMinInterval = Duration(days: 90);`
  - `bool shouldRequestReview({required int successCount, required DateTime? installTime, required DateTime? lastRequestAt, required DateTime now})`
  - `abstract class ReviewGateway { Future<bool> isAvailable(); Future<void> requestReview(); Future<void> openStoreListing(); Future<DateTime?> installTime(); }`
  - `class InAppReviewGateway implements ReviewGateway`：前三個方法轉呼叫 `InAppReview.instance`；`installTime()` 回傳 `(await PackageInfo.fromPlatform()).installTime`。
  - `final reviewGatewayProvider = Provider<ReviewGateway>((ref) => InAppReviewGateway());`

- [ ] **Step 1: 寫失敗測試**：設 `now = DateTime.utc(2026, 12, 4)`，基準參數為 `successCount: 2, installTime: now - 3 天, lastRequestAt: null`。
  - `'all thresholds met → true'`
  - `'successCount 1 → false'`
  - `'installed 3 days minus 1 minute ago → false'`
  - `'installTime null → false'`
  - `'last request 90 days minus 1 minute ago → false'`
  - `'last request exactly 90 days ago → true'`
- [ ] **Step 2:** `fvm flutter test test/services/play_review_test.dart` → FAIL（找不到檔案或符號）。
- [ ] **Step 3:** 依 Interfaces 實作（邊界用 `>=`）。
- [ ] **Step 4:** 同一個指令 → PASS。
- [ ] **Step 5:** 提交前檢查後 commit：`feat(review): add Play in-app review gateway and thresholds`

### Task 3: `ReviewPrompt` 與 app_shell 掛勾

**Files:**
- Create: `lib/state/review_prompt.dart`
- Modify: `lib/pages/app_shell.dart:121-135`（既有的 `ref.listen<UpdateProgress?>`）
- Test: `test/state/review_prompt_test.dart`、`test/pages/app_shell_test.dart`

**Interfaces:**
- Consumes: Task 1 `fromRecordUpdate`；Task 2 `ReviewGateway`、`reviewGatewayProvider`、`shouldRequestReview`
- Produces:
  - `bool countsAsSuccessfulUpdate(UpdateCompleted done)`
  - `class ReviewPrompt { ReviewPrompt({required ReviewGateway gateway, required bool isAndroid, DateTime Function()? now}); Future<void> onUpdateDialogClosed(UpdateCompleted done, {required bool otherDialogOpen}); Future<void> openStoreListing(); }`。`now` 預設為 `DateTime.now().toUtc()`；SharedPreferences 用 `SharedPreferences.getInstance()`，key 照 Global Constraints。`openStoreListing()` 在非 Android 時直接 return；例外寫 warning 後吞掉。
  - `final reviewPromptProvider = Provider<ReviewPrompt>((ref) => ReviewPrompt(gateway: ref.watch(reviewGatewayProvider), isAndroid: ref.watch(isAndroidProvider)));`

`onUpdateDialogClosed` 的流程：先檢查平台與 `countsAsSuccessfulUpdate`，不符合就 return；接著計次加一並寫回；如果 `otherDialogOpen` 就 return；再用 `shouldRequestReview` 判斷，不符合就 return；檢查 `isAvailable()`，false 就 return；寫入 `lastRequestAt = now`；最後呼叫 `requestReview()`，用 try/catch 包起來。每個 return 都要寫一行 info log，帶上 count、installAgeDays、sinceLastDays。

- [ ] **Step 1: 寫失敗測試**：`review_prompt_test.dart`，每個 test 先 `SharedPreferences.setMockInitialValues({})`；fake gateway 記錄呼叫次數，`installTime` 回傳 now − 4 天，`isAvailable` 可設定，`requestReview` 可設定成拋出例外；`now` 固定。
  - `'non-Android: no count, no request'` → `pref.reviewSuccessCount` 為 null、requestReview 0 次
  - `'not fromRecordUpdate: not counted'` / `'failedBanners non-empty: not counted'`
  - `'first success: count 1, no request'`
  - `'second success: requests once and stores lastRequestAt'` → requestReview 1 次，`pref.reviewLastRequestAt == now.millisecondsSinceEpoch`
  - `'third success right after: no request (90-day interval)'` → count 3、requestReview 累計仍為 1
  - `'otherDialogOpen: counted but no request'`
  - `'isAvailable false: no request, lastRequestAt not stored'`
  - `'requestReview throws: completes normally'`
- [ ] **Step 2:** `fvm flutter test test/state/review_prompt_test.dart` → FAIL。
- [ ] **Step 3:** 依 Interfaces 實作 `review_prompt.dart`。
- [ ] **Step 4:** 同一個指令 → PASS。
- [ ] **Step 5: 寫 app_shell 失敗測試**：在 `app_shell_test.dart` 新增 `testWidgets('closing a completed update dialog notifies ReviewPrompt', ...)`。用 `reviewPromptProvider.overrideWithValue(fake)`，fake 記錄收到的 `UpdateCompleted` 和 `otherDialogOpen`。把 repository 的 progress 設成 `UpdateCompleted(fromRecordUpdate: true, ...)`、pump，再 `clearProgress()`、pump，斷言 fake 收到一次呼叫、參數為那個 `UpdateCompleted`、`otherDialogOpen == false`。progress 要怎麼驅動，沿用該檔現有 repository 替身的寫法。
- [ ] **Step 6:** `fvm flutter test test/pages/app_shell_test.dart` → FAIL。
- [ ] **Step 7:** 在既有的 listen 回呼裡加上：`if (prev is UpdateCompleted && next == null) unawaited(ref.read(reviewPromptProvider).onUpdateDialogClosed(prev, otherDialogOpen: _releaseDialogOpen));`
- [ ] **Step 8:** 同一個指令 → PASS。
- [ ] **Step 9:** 提交前檢查後 commit：`feat(review): request Play review after successful record updates`

### Task 4: 設定頁「到 Google Play 評分」按鈕

**Files:**
- Modify: `lib/l10n/app_*.arb`（31 個檔，照翻譯表）
- Modify: `lib/pages/settings_page.dart:438-530`（`_AboutContent`）
- Test: `test/pages/settings_about_rate_button_test.dart`（容器設定沿用 `test/pages/settings_privacy_section_test.dart` 的 `_setupContainer` 寫法）

**Interfaces:**
- Consumes: Task 3 `reviewPromptProvider`、`ReviewPrompt.openStoreListing()`

- [ ] **Step 1: 寫失敗測試**（fake `ReviewPrompt` 記錄 `openStoreListing` 呼叫次數）：
  - `'Android: rate button sits on its own row below the check-update button'`：在 1200×900 和 360×800 兩種尺寸下，找得到 `ValueKey('settings.rateOnPlayButton')`；它的 `top` 大於等於「檢查更新」按鈕的 `bottom`；它的 `left` 等於版本文字的 `left`；`tester.takeException()` 為 null。
  - `'tap opens store listing'` → fake 被呼叫 1 次
  - `'non-Android: no rate button'` → `findsNothing`
- [ ] **Step 2:** `fvm flutter test test/pages/settings_about_rate_button_test.dart` → FAIL。
- [ ] **Step 3:** 在 31 個 ARB 加入字串；`fvm flutter gen-l10n`；在 `_AboutContent` 的 Wrap 那個 `SizedBox` 後面，用 `if (ref.watch(isAndroidProvider)) ...[SizedBox(height: AppSpacing.s), Align(alignment: AlignmentDirectional.centerStart, child: OutlinedButton.icon(...))]` 加入按鈕。
- [ ] **Step 4:** 同一個指令 → PASS；也跑 `fvm flutter test test/l10n test/pages/phone_layout_pages_test.dart`，確認都通過。
- [ ] **Step 5:** 提交前檢查後 commit：`feat(settings): add Rate on Google Play button`

## 原神版（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`）

### Task 5: 移植 Task 0–4

照鳴潮版 Task 0–4 的順序、測試、commit 訊息重做一遍，每個 task 各自 commit。差異如下：
- 套件 import 前綴是 `package:genshin_impact_wish_gacha_analyzer/...`。
- Task 1：只在 `lib/state/gacha_repository.dart:1018`（`_fetchAllBanners` 結尾）傳入 `fromRecordUpdate: true`。原神版沒有 `itemDetailsRefreshed`；重抓 HoYoWiki 圖片／更新 HoYoWiki 資料／雲端同步補圖都維持預設 false。
- Task 1 的測試：在 `test/state/gacha_repository_manual_test.dart` 現有的 `isA<UpdateCompleted>()` 斷言旁邊加上 `fromRecordUpdate` 為 true 的斷言，並在 `test/state/gacha_repository_refetch_test.dart:170` 加上為 false 的斷言。
- Task 4：`_AboutContent` 在 `lib/pages/settings_page.dart:316` 附近；結構跟鳴潮版相同。ARB 也是同樣 31 個檔、同一份翻譯表。

### Task 6: 兩個專案的 release 實跑

`in_app_review` 會帶進原生 Play Review 函式庫，依 CLAUDE.md 規定要用 release 版實際跑一次（兩個專案都要）。

- [ ] **Step 1:** 在模擬器上建置並安裝 release APK（沿用專案平常的 release 建置參數）。打開 App，到設定頁 →「關於」，確認評分按鈕獨立一行、手機直向和橫向都沒有溢出。點下去要能開啟 Play 商店頁，或在沒有 Play 的環境下靜默失敗、不會閃退。
- [ ] **Step 2:** 用 logcat 確認更新喚取紀錄成功、關掉完成對話框之後，有 `app.review` 的 log（側載安裝時應該看到 `review unavailable` 或因門檻未達而略過），而且沒有 R8 造成的 `ClassNotFoundException`。
- [ ] **Step 3:** 回報給使用者：評分視窗實際會不會出現，要等使用者把內測版上傳到 Play 內部測試軌後，用實機確認（上傳由使用者在本機手動進行）。
