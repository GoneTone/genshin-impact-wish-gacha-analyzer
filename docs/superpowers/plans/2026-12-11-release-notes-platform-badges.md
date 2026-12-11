# 更新日誌依平台調整下載徽章 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 更新日誌在 Windows 上隱藏 Windows 徽章；在 Android 上隱藏 Play 徽章、Play 審核提示與商標聲明，並把 Windows 徽章改連到該版本的 release 頁。

**Architecture:** 在 `releaseNotesHtml()` 轉成 DOM 後加一道 `_adaptDownloadBadges` 處理；平台與 release 頁網址由 `ReleaseNotesContent`（改成 `ConsumerWidget`，讀 `isAndroidProvider`）傳入。

鳴潮（`E:\IdeaProjects\wuthering-waves-convene-gacha-analyzer`）做 Task 1；原神（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`）做 Task 2，把同一份改動移植過去。

**Tech Stack:** Flutter、`package:html` DOM、flutter_riverpod、flutter_test。

**Spec:** `docs/superpowers/specs/2026-12-11-release-notes-platform-badges-design.md`

## Global Constraints

- 只處理「`<a>` 裡面包著 `<img>`」的徽章；正文純文字連結不動。
- Windows 徽章：`href` 以 `'${AppRepo.githubUrl}/releases/download/'` 開頭，且 `Uri.parse(href).path` 以 `.exe` 結尾。
- Play 徽章：`Uri.tryParse(href)?.host == 'play.google.com'`。
- Android 另外移除：文字含 `Google Play` 的 `.markdown-alert` 元素，以及文字含 `Google Play` 的 `<sub>`。
- log 用英文，logger 沿用 `ui.release_notes`；每次渲染都會跑，所以用 `fine` 等級。
- 所有宣告都要有一行 `///` dartdoc（中文、全形標點）。
- 提交前：`fvm dart format lib/ test/`、`fvm flutter analyze`（No issues found!）、`fvm flutter test`（All tests passed!），結束碼要確認是 0，不能只看管線最後一行。

## Review Focus

- 舊版 release 沒有下載段落時（v1.9.0 以前）：兩個平台的輸出都不變，也不會拋錯。→ Task 1 測試 `沒有徽章的內容兩平台都不變`。
- 正文用純文字寫出 Play 網址（v1.9.0 正文就有）：兩個平台都要保留。→ Task 1 測試 `正文純文字 Play 連結保留`。
- Android 上與 Play 無關的提示框（例如其他 `> [!CAUTION]`）：要保留。→ Task 1 測試 `Android 只移除提到 Google Play 的提示框`。
- Windows 徽章指向其他 repo 的 `.exe`：不視為本 App 的徽章，原樣保留。→ Task 1 測試 `其他 repo 的 exe 徽章不動`。
- Android 上點 Windows 徽章實際開啟 release 頁（provider 接線正確）。→ Task 1 widget 測試。

---

### Task 1: 依平台調整下載徽章

**Files:**
- Modify: `lib/widgets/dialogs/release_notes_content.dart`（`ReleaseNotesContent`、`releaseNotesHtml`，新增 `_adaptDownloadBadges`）
- Test: `test/widgets/dialogs/release_notes_content_test.dart`

**Interfaces:**
- Consumes: `isAndroidProvider`（`lib/state/platform.dart`）、`AppRepo.githubUrl`、`AppRelease.htmlUrl`、fixture `releaseBodyV1110`。
- Produces: `String releaseNotesHtml(String body, {required bool isAndroid, required String releasePageUrl})`。

- [ ] **Step 1: 調整既有測試呼叫點並寫新的失敗測試**

既有 `releaseNotesHtml(x)` 呼叫全部改用檔內 helper：

```dart
/// 以桌面版規則轉換 [body]，供不在意平台的既有測試使用。
String _html(String body) =>
    releaseNotesHtml(body, isAndroid: false, releasePageUrl: _pageUrl);

/// 測試用的 release 頁網址。
const _pageUrl = 'https://github.com/o/r/releases/tag/v1.0.0';
```

`_pumpNotes` 加 `bool isAndroid = false` 參數，傳給 `ProviderScope(overrides: [isAndroidProvider.overrideWithValue(isAndroid)])`；`AppRelease.htmlUrl` 改用 `_pageUrl`。

在 `group('依平台調整下載徽章', ...)` 內新增（`exe` = `'${AppRepo.githubUrl}/releases/download/v1.11.0/Wuthering_Waves_Convene_Gacha_Analyzer-Setup-1.11.0.exe'`，`play` = `'https://play.google.com/store/apps/details?id=tw.reh.wuwa.gacha'`）：

```dart
test('Windows 只移除 Windows 徽章', () {
  final out = releaseNotesHtml(releaseBodyV1110, isAndroid: false, releasePageUrl: _pageUrl);
  expect(out, isNot(contains('.exe')));
  expect(out, contains('href="$play"'));
  expect(out, contains('markdown-alert'));
  expect(out, contains('Google LLC'));
});

test('Android 移除 Play 徽章、提示框、商標聲明，Windows 徽章改連 release 頁', () {
  final out = releaseNotesHtml(releaseBodyV1110, isAndroid: true, releasePageUrl: _pageUrl);
  expect(out, isNot(contains('play.google.com')));
  expect(out, isNot(contains('markdown-alert')));
  expect(out, isNot(contains('Google LLC')));
  expect(out, isNot(contains('.exe')));
  expect(out, contains('<a href="$_pageUrl"><img'));
});

test('正文純文字 Play 連結保留', () {
  for (final android in [false, true]) {
    expect(
      releaseNotesHtml('Get it (<$play>).', isAndroid: android, releasePageUrl: _pageUrl),
      contains('href="$play"'),
    );
  }
});

test('Android 只移除提到 Google Play 的提示框', () {
  final out = releaseNotesHtml('> [!CAUTION]\n> careful', isAndroid: true, releasePageUrl: _pageUrl);
  expect(out, contains('careful'));
});

test('其他 repo 的 exe 徽章不動', () {
  const other = 'https://github.com/x/y/releases/download/v1/a.exe';
  final out = releaseNotesHtml('<a href="$other"><img src="b.svg"></a>', isAndroid: false, releasePageUrl: _pageUrl);
  expect(out, contains('href="$other"'));
});

test('沒有徽章的內容兩平台都不變', () {
  const body = '## Hi\n\n- fix by @GoneTone';
  expect(
    releaseNotesHtml(body, isAndroid: true, releasePageUrl: _pageUrl),
    releaseNotesHtml(body, isAndroid: false, releasePageUrl: _pageUrl),
  );
});
```

widget 測試（仿照既有「點擊連結內的徽章圖片」測試的 `installFakeUrlLauncher`、`runAsync` 等圖片載入的寫法）：

```dart
testWidgets('Android 點 Windows 徽章開啟 release 頁', (tester) async {
  final launcher = installFakeUrlLauncher();
  await _pumpNotes(tester, '<a href="$exe"><img src="https://example.invalid/w.svg" alt="Download for Windows" height="80"></a>', isAndroid: true);
  // ...同既有測試等圖片載入
  await tester.tap(find.text('Download for Windows'));
  await tester.pumpAndSettle();
  expect(launcher.launched, [_pageUrl]);
});
```

- [ ] **Step 2: 執行測試確認失敗**

Run: `fvm flutter test test/widgets/dialogs/release_notes_content_test.dart`
Expected: 編譯失敗，訊息是 `releaseNotesHtml` 沒有具名參數 `isAndroid`。

- [ ] **Step 3: 實作**

- `releaseNotesHtml(String body, {required bool isAndroid, required String releasePageUrl})`：在 `_unwrapUnsupported(fragment)` 之後呼叫 `_adaptDownloadBadges(fragment, isAndroid: isAndroid, releasePageUrl: releasePageUrl)`。dartdoc 補上一句：依平台調整下載徽章（見 [_adaptDownloadBadges]）。
- `void _adaptDownloadBadges(dom.DocumentFragment root, {required bool isAndroid, required String releasePageUrl})`：依 Global Constraints 的規則處理。
  - 桌面版移除 Windows 徽章。
  - Android 移除 Play 徽章、符合條件的 `.markdown-alert` 和 `<sub>`，並把 Windows 徽章的 `href` 設成 `releasePageUrl`。
  - 最後記錄 `_log.fine('Adapted download badges: platform=${isAndroid ? 'android' : 'desktop'} removed=$n retargeted=$m')`。
- `ReleaseNotesContent` 改成 `ConsumerWidget`，`build(context, ref)` 中以 `ref.watch(isAndroidProvider)` 和 `release.htmlUrl` 呼叫 `releaseNotesHtml`。

- [ ] **Step 4: 執行測試確認通過**

Run: `fvm flutter test test/widgets/dialogs/release_notes_content_test.dart`
Expected: All tests passed!（既有的「v1.11.0 實際內容正確渲染」仍斷言 `Google LLC`，在桌面預設下應通過）

- [ ] **Step 5: 全套品質檢查**

依序執行 `fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test`，每一步都確認結束碼為 0。
Expected: `No issues found!`、`All tests passed!`

- [ ] **Step 6: Commit**

```bash
git add lib/widgets/dialogs/release_notes_content.dart test/widgets/dialogs/release_notes_content_test.dart
git commit -m "feat(release-notes): hide same-platform download badges and retarget Windows badge on Android"
```

（commit message 結尾加上 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`）

### Task 2: 移植到原神專案

**Files（皆在 `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`）:**
- Modify: `lib/widgets/dialogs/release_notes_content.dart`
- Test: `test/widgets/dialogs/release_notes_content_test.dart`
- Create: `docs/superpowers/specs/2026-12-11-release-notes-platform-badges-design.md`、`docs/superpowers/plans/2026-12-11-release-notes-platform-badges.md`（從鳴潮複製）

**Interfaces:**
- Consumes: Task 1 完成後的鳴潮版 `releaseNotesHtml`、`_adaptDownloadBadges`、`ReleaseNotesContent`，以及新增的測試。
- Produces: 與 Task 1 相同的簽名。

與鳴潮的差異只有以下幾處，其餘照搬：

| 項目 | 鳴潮 | 原神 |
|---|---|---|
| package | `wuthering_waves_convene_gacha_analyzer` | `genshin_impact_wish_gacha_analyzer` |
| fixture | `releaseBodyV1110` | `releaseBodyV190` |
| 測試 `exe` | `.../v1.11.0/Wuthering_Waves_Convene_Gacha_Analyzer-Setup-1.11.0.exe` | `.../v1.9.0/Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.9.0.exe` |
| 測試 `play` | `...?id=tw.reh.wuwa.gacha` | `...?id=tw.reh.genshin.gacha` |

- [ ] **Step 1: 在原神 repo 從 `master` 開分支 `feat/release-notes-platform-badges`，並複製 spec 與 plan**
- [ ] **Step 2: 依上表移植 Task 1 新增和修改的測試，執行後確認編譯失敗（同 Task 1 Step 2）**
- [ ] **Step 3: 移植 Task 1 的實作**
- [ ] **Step 4: 執行全套品質檢查（同 Task 1 Step 5），結束碼為 0**
- [ ] **Step 5: Commit**（docs 一個 commit、實作一個 commit，message 與鳴潮相同）
