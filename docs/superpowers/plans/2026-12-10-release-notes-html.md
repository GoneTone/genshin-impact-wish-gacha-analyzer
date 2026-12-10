# 更新日誌支援 HTML 顯示 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 讓 App 內更新日誌正確渲染 release body 裡的 HTML（含 SVG 徽章、`<sub>`、表格、GitHub 提示框），鳴潮與原神兩專案同步。

**Architecture:** `linkifyGithubReferences(body)` → `markdownToHtml(..., ExtensionSet.gitHubWeb)` → 既有 `AppHtml`（flutter_html）。`AppHtml` 預設掛上 SVG 與表格 extension。移除 markdown_widget 與其 workaround。

**Tech Stack:** Flutter（fvm）、flutter_html 3.0.0、flutter_html_svg 3.0.0、flutter_html_table 3.0.0、markdown 7.x。

**Spec:** `docs/superpowers/specs/2026-12-10-release-notes-html-design.md`

## Global Constraints

- Flutter／Dart 指令一律 `fvm flutter`／`fvm dart`；格式化只跑 `fvm dart format lib/ test/`。
- 新依賴：`flutter_html_svg: ^3.0.0`、`flutter_html_table: ^3.0.0`、`markdown: ^7.3.0`（直接 import 須列為直接依賴）；移除 `markdown_widget`。
- `html` 套件版本釘選（`<0.15.7`）不得更動。
- 所有宣告（含 private）要有一行 `///` dartdoc；註解與 dartdoc 用繁中全形標點。
- log 訊息一律英文，Logger 名稱沿用 `ui.*` 樹（本功能用 `ui.release_notes`）；例外以 `warning('...', e, st)` 傳入，不串進訊息。
- Commit message 英文、conventional commits，結尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- 兩專案各開 `feat/release-notes-html` 分支（從 `master`）；**不 push**。
- 每次 commit 前：format → analyze（`No issues found!`）→ test（`All tests passed!`），先確認結束碼為 0 再另步 commit。

## Review Focus

1. 窄寬度（手機直向約 320 px）下的多欄表格：不得 RenderFlex overflow 或拋例外 → Task 2 測試 `narrow table does not overflow`。
2. 圖片載入失敗（離線、網址失效）：不得拋出未處理例外、對話框其他內容照常 → Task 1 測試 `broken image does not throw`。
3. 正文裡的字面角括號（例 `` `List<String>` ``、`a < b`）：須原樣顯示，不能被當標籤吞掉 → Task 2 測試 `literal angle brackets stay visible`。
4. `<a><img></a>` 巢狀連結：轉換後 HTML 仍保留連結包圖片結構 → Task 2 `releaseNotesHtml` 單元測試；實際點擊於 Task 3 手動驗證。
5. 暗色模式下連結、程式碼底色、表格框線的對比 → Task 3 手動驗證（亮／暗各看一次）。

---

### Task 1: `AppHtml` 預設支援 SVG 與表格（鳴潮）

**Files:**
- Modify: `pubspec.yaml`（加 `flutter_html_svg`、`flutter_html_table`）
- Modify: `lib/widgets/app_html.dart`
- Test: `test/widgets/app_html_test.dart`

**Interfaces:**
- Produces: `AppHtml(data:, style:)` 簽名不變；內部 `Html(extensions: const [SvgHtmlExtension(), TableHtmlExtension()])`。

- [ ] **Step 1: 開分支** `git switch -c feat/release-notes-html`
- [ ] **Step 2: 加依賴** `fvm flutter pub add flutter_html_svg:^3.0.0 flutter_html_table:^3.0.0`；確認 `pubspec.lock` 的 `html` 仍為 0.15.6。
- [ ] **Step 3: 寫失敗測試**（加進 `app_html_test.dart`）

```dart
testWidgets('預設掛上 SVG 與表格 extension', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppHtml(data: 'x'))));
  final html = tester.widget<Html>(find.byType(Html));
  expect(html.extensions.whereType<SvgHtmlExtension>(), hasLength(1));
  expect(html.extensions.whereType<TableHtmlExtension>(), hasLength(1));
});

testWidgets('table 內容會渲染', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppHtml(
    data: '<table><tr><th>H1</th></tr><tr><td>C1</td></tr></table>'))));
  await tester.pumpAndSettle();
  expect(find.textContaining('C1', findRichText: true), findsOneWidget);
});

testWidgets('broken image does not throw', (tester) async {
  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppHtml(
    data: '<p>before</p><img src="https://example.invalid/x.png" alt="Badge"><p>after</p>'))));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  expect(find.textContaining('after', findRichText: true), findsOneWidget);
});
```

- [ ] **Step 4: 跑測試確認失敗** `fvm flutter test test/widgets/app_html_test.dart` → 前兩個 FAIL（extensions 為空／表格文字不存在）。
- [ ] **Step 5: 實作**：`AppHtml.build` 的 `Html` 加 `extensions: const [SvgHtmlExtension(), TableHtmlExtension()]`；更新 class dartdoc 註明支援 SVG 與表格。若 `broken image` 測試失敗，於 `AppHtml` 以 `ImageExtension`／錯誤處理讓載入失敗時顯示 `alt` 文字或不顯示，不得拋例外。
- [ ] **Step 6: 跑測試確認通過** 同上指令 → PASS；再跑 `fvm flutter test test/widgets/dialogs/gacha_item_detail_dialog_test.dart`（若存在）確認物品詳情不受影響。
- [ ] **Step 7: format／analyze／全部 test 後 commit**

```bash
git add pubspec.yaml pubspec.lock lib/widgets/app_html.dart test/widgets/app_html_test.dart
git commit -m "feat(html): support SVG images and tables in AppHtml"
```

---

### Task 2: 更新日誌改用 HTML 渲染（鳴潮）

**Files:**
- Modify: `pubspec.yaml`（加 `markdown: ^7.3.0`、移除 `markdown_widget`）
- Modify: `lib/widgets/dialogs/release_notes_content.dart`
- Modify: `lib/widgets/legacy_material_bridge.dart`（dartdoc 中 markdown_widget 的舉例改掉，不再提已移除的套件）
- Test: `test/widgets/dialogs/release_notes_content_test.dart`（整檔改寫）
- Possibly modify: `test/widgets/dialogs/new_version_dialog_test.dart`、`current_release_dialog_test.dart`（只在 finder 找不到 flutter_html 產生的 `RichText` 時，把 `find.text*` 加上 `findRichText: true`，不改斷言意義）
- Commit: spec 與本計畫檔

**Interfaces:**
- Consumes: Task 1 的 `AppHtml`；既有 `linkifyGithubReferences(String) -> String`。
- Produces: top-level `String releaseNotesHtml(String body)`（在 `release_notes_content.dart`）；刪除 `releaseNotesMarkdownConfig`、`releaseNotesMarkdownGenerator`、`_ReleaseLinkNode`。

- [ ] **Step 1: 改依賴** `fvm flutter pub add markdown:^7.3.0`、`fvm flutter pub remove markdown_widget`；`grep -rn markdown_widget lib test` 只剩待改的檔案。
- [ ] **Step 2: 改寫測試檔**，保留 `_renderedText` helper，測試如下：

```dart
group('releaseNotesHtml', () {
  test('保留原生 HTML：連結包圖片、sub', () {
    final out = releaseNotesHtml(
      '<a href="https://x.test/dl"><img src="https://x.test/b.svg" alt="DL" height="80"></a>\n\n<sub>tm</sub>');
    expect(out, contains('<a href="https://x.test/dl"><img'));
    expect(out, contains('<sub>tm</sub>'));
  });
  test('GFM 表格與提示框', () {
    expect(releaseNotesHtml('|a|b|\n|-|-|\n|1|2|'), contains('<table>'));
    expect(releaseNotesHtml('> [!CAUTION]\n> careful'), contains('markdown-alert'));
  });
  test('套用 GitHub 精簡連結', () {
    expect(releaseNotesHtml('by @GoneTone in ${AppRepo.githubUrl}/pull/70'),
        contains('>#70</a>'));
  });
});

testWidgets('連結前後空白正確', ...);           // 沿用原資料，斷言 '@GoneTone in #70' 且無 '@GoneTone  in'
testWidgets('不外露 HTML 原始碼', ...);         // 以 ReleaseNotesContent 渲染含 <sub>、<br>、<table>（不含 <img>）的 body，_renderedText 不含 '<sub'、'<br'、'<table'、'[!CAUTION]'
testWidgets('literal angle brackets stay visible', ...); // body '`List<String>` and a < b'，_renderedText 含 'List<String>' 與 'a < b'
testWidgets('narrow table does not overflow', ...);      // SizedBox(width: 320) 內渲染 8 欄表格，pumpAndSettle 後 takeException() 為 null
```

widget 測試以 `MaterialApp(builder: LegacyMaterialBridge…, home: Scaffold(body: SingleChildScrollView(child: ReleaseNotesContent(release: …))))` 包裝，`AppRelease` 建法比照 `current_release_dialog_test.dart` 的 `_release`；需要 l10n 時加 `localizationsDelegates: appLocalizationsDelegates`。

- [ ] **Step 3: 跑測試確認失敗** `fvm flutter test test/widgets/dialogs/release_notes_content_test.dart` → 編譯失敗（`releaseNotesHtml` 未定義）。
- [ ] **Step 4: 實作 `String releaseNotesHtml(String body)`**：`markdownToHtml(linkifyGithubReferences(body), extensionSet: ExtensionSet.gitHubWeb)`；`try/catch` 包起來，失敗時 `Logger('ui.release_notes').warning('Markdown conversion failed (len=${body.length}); falling back to plain text', e, st)`，回傳 `const HtmlEscape().convert(body).replaceAll('\n', '<br>')`。
- [ ] **Step 5: `ReleaseNotesContent` 改用 `AppHtml(data: releaseNotesHtml(release.body), style: _releaseNotesStyle(theme))`**，刪除 markdown 相關三個宣告。`Map<String, Style> _releaseNotesStyle(ThemeData theme)` 的決定值：
  - `body`：`margin: Margins.zero`、`padding: HtmlPaddings.zero`（貼齊卡片內距）。
  - `h1`／`h2`／`h3`：字級對應 `textTheme.titleLarge`／`titleMedium`／`titleSmall`，`fontWeight: FontWeight.w700`。
  - `blockquote`、`.markdown-alert`：左框線 3 px `tokens.borderSubtle`、`padding` 左 `AppSpacing.s`、`margin` 左右 0；`.markdown-alert-title` 粗體。
  - `code`：等寬字型、背景 `colorScheme.surfaceContainerHighest`；`pre` 同背景並加 `AppSpacing.s` 內距。
  - `table`、`th`、`td`：框線 1 px `tokens.borderSubtle`，`th`／`td` 內距上下 4、左右 8。
  - `sub`：`fontSize: FontSize.smaller`、顏色 `tokens.textMuted`。
- [ ] **Step 6: 跑測試確認通過** 同 Step 3 指令 → PASS。
- [ ] **Step 7: 全部測試** `fvm flutter test`；`new_version_dialog_test` 中 `find.textContaining('Notes v1.2.0')` 若找不到，依上方 Files 說明加 `findRichText: true`。
- [ ] **Step 8: format／analyze／test 全綠後 commit**

```bash
git add pubspec.yaml pubspec.lock lib/widgets/dialogs/release_notes_content.dart lib/widgets/legacy_material_bridge.dart test/ docs/superpowers/specs/2026-12-10-release-notes-html-design.md docs/superpowers/plans/2026-12-10-release-notes-html.md
git commit -m "feat(release-notes): render HTML in release notes via AppHtml"
```

---

### Task 3: 實機檢視（鳴潮）

- [ ] **Step 1: Windows**：`fvm flutter run -d windows`，設定頁「查看更新內容」開 v1.11.0；寬視窗與窄視窗（約 500 px 寬）各看一次，亮／暗模式各一次。確認：兩個徽章顯示（SVG 也有）、點擊開瀏覽器、`<sub>` 為小字、CAUTION 提示框有左框線、無溢出。
- [ ] **Step 2: Android 模擬器**：依 T3 device 工具開模擬器，直向與橫向各開一次同一對話框，檢查同上。
- [ ] **Step 3**：發現問題就回 Task 2 調樣式並補測試，重新 commit（`fix(release-notes): ...`）。若圖片在 `<a>` 內點擊沒反應，於 `AppHtml` 補上處理並加測試。

---

### Task 4: 原神版同步

**Repo:** `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`（package 名 `genshin_impact_wish_gacha_analyzer`）

差異點：`AppHtml.onLinkTap` 呼叫為 `openExternalUrlString(url)`（維持原樣）；`release_notes_content_test.dart` 的 PR 網址寫死原神 repo；`AppHtml` 在物品詳情有兩處使用（`gacha_item_detail_dialog.dart:673`、`:739`）。

- [ ] **Step 1**：開 `feat/release-notes-html` 分支；複製 spec 與本計畫到原神 repo 同路徑。
- [ ] **Step 2**：重做 Task 1（含三個測試）→ format／analyze／test → commit 同訊息。
- [ ] **Step 3**：重做 Task 2（含所有測試、`legacy_material_bridge.dart` 註解）→ commit 同訊息。
- [ ] **Step 4**：重做 Task 3 的 Windows 與 Android 檢視（以原神最新 release body 為準）。
- [ ] **Step 5**：回報兩個 repo 的分支名與 commit SHA，不 push。
