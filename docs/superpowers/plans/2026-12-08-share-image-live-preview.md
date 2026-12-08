# 分享圖設定即時預覽 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 分享圖設定視窗內顯示實際成品預覽（3 倍 PNG），依設定組合延遲暫存，動作直接使用預覽 PNG，點擊可全螢幕放大；鳴潮版與原神版同步。

**Architecture:** helper 把「依選項產生 PNG」包成 `ShareImageRenderer` 函式交給設定視窗（第一次呼叫才預載圖示、只預載一次），視窗自己管理暫存 `Map<ShareImageOptions, Uint8List>`、單一渲染佇列與預覽狀態，按下動作時回傳 `(png, action, options)`，helper 再走既有 `deliverShareImage`。預覽框是獨立 widget；全螢幕放大重用 `showZoomableImageOverlay`，新增解碼尺寸上限參數。

**Tech Stack:** Flutter（FVM 釘版，`material_ui`）、Riverpod 3、`path_provider`、`logging`、flutter_test。

**Spec:** `docs/superpowers/specs/2026-12-08-share-image-live-preview-design.md`

## Global Constraints

- 所有 Flutter／Dart 指令用 `fvm flutter`／`fvm dart`；commit 前依序 `fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`），先確認 exit code 為 0 再另外下 commit，不要用管線接 `tail`。
- 不要 git push。鳴潮版在 `feat/share-image-live-preview`（已建立），原神版另開同名分支。
- 新視窗一律 `AppDialog`；手機判斷用 `isCompactLayout`／`phoneOrientationOf`。
- 新字串 31 種語言 ARB 全翻（`lib/l10n/app_*.arb`），用各語既有「分享圖」用語；省略號用 ASCII `...`；`fvm flutter gen-l10n` 後再編譯。
- log 一律英文、命名空間 `share.image`；例外寫成 `warning('...', e, st)`，不把 `$e` 串進訊息。
- 所有宣告寫一行 `///` dartdoc（Flutter override 除外）；註解與 dartdoc 用繁中全形標點。
- commit message 英文 conventional commits，結尾 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- 預覽 `pixelRatio` 維持 `renderWidgetToPng` 預設 3.0，寬 `kShareCardWidth`（1200）。
- 放大檢視解碼上限：寬 ≤ `MediaQuery.sizeOf(context).width × devicePixelRatio × 2`（取整），高 ≤ 8192，等比縮小。
- 載入動畫與 `CircularProgressIndicator` 會無限重播：涉及「產生中」狀態的 widget test 不可用 `pumpAndSettle`，改用 `Completer` 控制渲染並 `pump()`／`pump(Duration)`。

## Review Focus

1. **產生中關閉視窗**：按 ✕／取消／返回時渲染還在跑 → 不得 `setState` after dispose、helper 必須等渲染結束才 dispose `ui.Image`。測試在 Task 5（`closing mid-render disposes after render completes`）與 Task 4（`closing while pending does not throw`）。
2. **產生中連續切換**：深→淺→深→開 UID 快速切換 → 畫面與回傳 PNG 一律對應「目前選項」，按鈕只在目前選項有 PNG 時啟用。測試在 Task 4（`switching during render shows current options`）。
3. **超長分享卡放大**：卡池很多時 PNG 高度破萬 → 放大檢視用 `ResizeImage` 限制解碼，不顯示空白。測試在 Task 2。
4. **長語系擠版**：德文／俄文等長字串在右欄 280 寬與手機直向按鈕列 → 不溢出。沿用既有 locale-fit 測試並擴充到三種版面，在 Task 4。
5. **重新開啟視窗後放大看到舊圖**：同一個 app 執行期內第二次開分享圖（資料已更新）→ 放大檢視不得顯示上一次的圖。以「每個視窗實例獨立檔名」避免 `FileImage` 依路徑快取，在 Task 4（`zoom file path is unique per dialog session`）。

---

## 鳴潮版（本 repo）

### Task 1: `ShareImageOptions` 相等性

**Files:**
- Modify: `lib/models/share_image_options.dart`
- Test: `test/models/share_image_options_test.dart`（新建）

**Interfaces:**
- Produces: `ShareImageOptions` 實作 `operator ==` 與 `hashCode`（比較 `brightness`、`showFullUid`），可當 `Map` key。

- [ ] **Step 1: 寫失敗測試** `ShareImageOptions equality`：`ShareImageOptions(brightness: Brightness.light, showFullUid: true)` 與同值實例 `==` 且 `hashCode` 相同；與 `showFullUid: false` 不相等；`{a: 1}[sameValue] == 1`。
- [ ] **Step 2: 執行** `fvm flutter test test/models/share_image_options_test.dart`，預期 FAIL。
- [ ] **Step 3: 實作** `==`／`hashCode`（`Object.hash(brightness, showFullUid)`）。
- [ ] **Step 4: 執行同一測試**，預期 PASS。
- [ ] **Step 5: Commit**（連同 spec 與本計畫）：`feat(share): add value equality to ShareImageOptions`，加入 `docs/superpowers/specs/2026-12-08-share-image-live-preview-design.md`、`docs/superpowers/plans/2026-12-08-share-image-live-preview.md`。

### Task 2: `ZoomableImageOverlay` 解碼尺寸上限

**Files:**
- Modify: `lib/widgets/dialogs/zoomable_image_overlay.dart`（`showZoomableImageOverlay`、`ZoomableImageOverlay` 建構子、`_imageProvider` 第 111 行）
- Test: `test/widgets/dialogs/zoomable_image_overlay_test.dart`

**Interfaces:**
- Produces: `showZoomableImageOverlay(BuildContext context, {required File imageFile, String? suggestedFileName, int? maxDecodeWidth, int? maxDecodeHeight})`；`ZoomableImageOverlay` 新增同名兩個 `final int?` 欄位。兩者皆 null 時行為完全不變。

- [ ] **Step 1: 寫失敗測試**
  - `uses FileImage when no decode limit`：開 overlay 後 `find.byType(Image)` 的 `image` 是 `FileImage`。
  - `wraps in ResizeImage when decode limit given`：傳 `maxDecodeWidth: 800, maxDecodeHeight: 8192` → `image` 是 `ResizeImage`，`width == 800`、`height == 8192`、`policy == ResizeImagePolicy.fit`、`allowUpscaling == false`。
- [ ] **Step 2: 執行**該測試檔，預期新測試 FAIL。
- [ ] **Step 3: 實作**：`_imageProvider` 型別改為 `ImageProvider<Object>`；任一上限非 null 時 `ResizeImage(FileImage(file), width:, height:, policy: ResizeImagePolicy.fit)`。既有 `_stream` 取 intrinsic size 的邏輯照用（拿到的是縮小後尺寸，縮放計算本來就以它為準）。
- [ ] **Step 4: 執行**整個 `zoomable_image_overlay_test.dart` 與 `test/widgets/dialogs/gacha_item_detail_dialog*` 相關測試，預期全 PASS（物品詳情不受影響）。
- [ ] **Step 5: Commit**：`feat(zoom): allow capping decode size in zoomable image overlay`。

### Task 3: 預覽框 widget 與新字串

**Files:**
- Create: `lib/widgets/share/share_image_preview.dart`
- Modify: `lib/l10n/app_*.arb`（31 個）
- Test: `test/widgets/share/share_image_preview_test.dart`

**Interfaces:**
- Produces:
  - `class ShareImagePreview extends StatelessWidget`：`const ShareImagePreview({super.key, required Uint8List? png, required bool failed, required double aspectRatio, required VoidCallback onRetry, required VoidCallback onZoom})`。`png == null && !failed` → 產生中；`failed` → 失敗；否則 → 已完成。`aspectRatio` 是寬／高，產生中的佔位區塊用它。
  - `double pngAspectRatio(Uint8List png)`：讀 PNG IHDR（`ByteData.sublistView(png)` 的 `getUint32(16)` 寬、`getUint32(20)` 高）回傳寬／高。
  - `const double kShareCardDefaultAspectRatio = 1200 / 1600;`（尚無圖時的佔位比例）
  - ARB 新 key：`shareImagePreviewGenerating`（zh：`正在產生預覽...`）、`shareImagePreviewFailed`（zh：`預覽產生失敗`）、`shareImagePreviewZoom`（zh：`放大檢視`）。

- [ ] **Step 1: 31 個 ARB 加三個 key**（`app_zh.arb` 用上面字串；其他語言比照各自 `shareImage*` 既有用語翻譯），執行 `fvm flutter gen-l10n`。
- [ ] **Step 2: 寫失敗測試**
  - `pngAspectRatio reads IHDR`：用 `ui.Image` → `toByteData(format: png)` 產生 30×60 PNG，結果 `0.5`。
  - `loading shows skeleton and generating label`：`png: null, failed: false` → 找得到 `l.shareImagePreviewGenerating` 與 `CircularProgressIndicator`，找不到 `Image`。（用 `pump()`，不可 `pumpAndSettle`）
  - `ready shows image and zoom tap calls onZoom`：給有效 PNG → 有 `Image`；點圖片 `onZoom` 被呼叫 1 次；放大鈕 tooltip 為 `l.shareImagePreviewZoom`，點擊也呼叫 `onZoom`。
  - `failed shows retry`：`failed: true` → 顯示 `l.shareImagePreviewFailed` 與 `l.actionRetry`，點擊呼叫 `onRetry`；點預覽區不呼叫 `onZoom`。
  - `reduced motion stops pulse`：`MediaQuery(data: MediaQueryData(disableAnimations: true))` 下產生中狀態 `pump(Duration(seconds: 2))` 後佔位區塊透明度維持不變。
- [ ] **Step 3: 執行**測試，預期 FAIL。
- [ ] **Step 4: 實作** `ShareImagePreview`：
  - 外框：圓角 12、背景 `tokens.surfaceBackground`。
  - 已完成：`LayoutBuilder` 取寬 → `SingleChildScrollView` 內 `Image.memory(png, cacheWidth: (寬 × devicePixelRatio).round(), gaplessPlayback: true, fit: BoxFit.fitWidth)`，外包 `MouseRegion(cursor: SystemMouseCursors.zoomIn)`＋`GestureDetector(onTap: onZoom)`；右上角 `IconButton(Icons.zoom_in, tooltip: l.shareImagePreviewZoom)`。
  - 產生中：`AspectRatio(aspectRatio)` 的圓角區塊（`tokens.surfaceCardHigh`），`AnimationController` 1200ms `repeat(reverse: true)` 驅動透明度 0.45↔1.0；`MediaQuery.disableAnimationsOf(context)` 為 true 時不啟動。中央疊膠囊：16px `CircularProgressIndicator(strokeWidth: 2)`＋`shareImagePreviewGenerating`。需要動畫故內部拆一個 private `StatefulWidget`。
  - 失敗：置中 `Icons.error_outline`＋`shareImagePreviewFailed`＋`TextButton(actionRetry)`。
- [ ] **Step 5: 執行**測試，預期 PASS。
- [ ] **Step 6: Commit**：`feat(share): add share image preview pane`。

### Task 4: 設定視窗改為即時預覽

**Files:**
- Modify: `lib/widgets/dialogs/share_image_dialog.dart`（整份改寫）
- Test: `test/widgets/dialogs/share_image_dialog_test.dart`（整份改寫，保留 Android／Windows「分享」鈕與 locale-fit 測試的意圖）

**Interfaces:**
- Consumes: Task 1 `ShareImageOptions ==`；Task 2 `showZoomableImageOverlay(..., maxDecodeWidth:, maxDecodeHeight:)`；Task 3 `ShareImagePreview`、`pngAspectRatio`、`kShareCardDefaultAspectRatio`。
- Produces:
  - `typedef ShareImageRenderer = Future<Uint8List> Function(ShareImageOptions options);`
  - `typedef ShareImageSelection = ({Uint8List png, ShareImageOptions options, ShareImageAction action});`
  - `Future<ShareImageSelection?> showShareImageDialog(BuildContext context, {required Brightness initialBrightness, required ShareImageRenderer render, required String suggestedName})`；null＝取消。

- [ ] **Step 1: 寫失敗測試**（`_host` 注入假 `render`：記錄呼叫的 options、回傳由測試控制的 `Completer<Uint8List>`；PNG 用小張實圖）
  - `renders initial options once on open`：開啟後 `render` 被呼叫 1 次，參數 `ShareImageOptions(brightness: dark, showFullUid: false)`。
  - `actions disabled while pending, enabled when ready`：Completer 未完成時儲存／複製按鈕 `onPressed == null`；complete 後啟用。
  - `switching to new combo renders, switching back uses cache`：完成深色 → 點淺色（第 2 次呼叫）→ 完成 → 點深色：呼叫次數仍為 2，且無佔位文字。
  - `switching during render shows current options`：深色 pending 時點淺色 → 不立即呼叫第 2 次；完成深色後自動呼叫淺色；淺色完成前按鈕停用；完成後按儲存，回傳的 `png` 是淺色那份、`options.brightness == light`。
  - `failure shows retry and retry re-renders current`：Completer `completeError` → 顯示重試、按鈕停用；點重試 → 再呼叫一次同 options。
  - `save/copy/share return current png`：沿用現有三個動作測試，改為斷言 `result.png` 與 `result.action`；Android 才有分享鈕。
  - `closing while pending does not throw`：pending 時點 ✕ → 回傳 null；之後 complete Completer，`tester.takeException()` 為 null。
  - `zoom file path is unique per dialog session`：把寫檔的目錄以 `@visibleForTesting` 頂層變數 `shareImagePreviewTempDirOverride`（`Directory?`）指到 `Directory.systemTemp.createTempSync()`；開兩次視窗各點放大 → 兩次寫出的檔案路徑不同；視窗關閉後該檔被刪除。
  - 版面（`t.view.physicalSize`／`devicePixelRatio = 1`，`debugDefaultTargetPlatformOverride`）：
    - `desktop lays preview left of settings`：Windows、1280×800 → 預覽框 `getTopLeft.dx` < 主題 `SegmentedButton` 的 dx，且兩者 top 差 < 100。
    - `phone portrait stacks preview above settings`：Android、390×844 → 預覽框 bottom ≤ `SegmentedButton` top。
    - `phone landscape lays side by side`：Android、844×390 → 同桌面斷言。
    - 三種版面皆無 overflow 例外；locale-fit 擴充：`de`、`ru`、`ja` 在三種版面下無 overflow。
- [ ] **Step 2: 執行**測試，預期 FAIL。
- [ ] **Step 3: 實作**
  - 狀態：`_options`、`_cache`、`_rendering`、`_failed`（`ShareImageOptions?`）、`_aspectRatio`（初值 `kShareCardDefaultAspectRatio`，每次成功取 `pngAspectRatio` 更新）、`_sessionId = DateTime.now().microsecondsSinceEpoch`。
  - 排程演算法（同一時間只跑一個；結果一律入暫存；只顯示目前選項）：

    ```dart
    void _ensureRendered() {
      if (_rendering || _cache.containsKey(_options) || _failed == _options) return;
      final target = _options;
      _rendering = true;
      widget.render(target).then((png) {
        _cache[target] = png;
        _aspectRatio = pngAspectRatio(png);
      }, onError: (Object e, StackTrace st) {
        if (target == _options) _failed = target;
      }).whenComplete(() {
        _rendering = false;
        if (!mounted) return;
        setState(() {});
        _ensureRendered();
      });
    }
    ```

    選項變更時：`_failed = null`、若命中暫存記 `Logger('share.image').info('preview cache hit brightness=... showFullUid=...')`、`setState`、`_ensureRendered()`。重試：`_failed = null` 後 `_ensureRendered()`。`initState` 呼叫一次。
  - 版面：`AppDialog(size: AppDialogSize.xl, title: ..., content: ..., actions: ...)`，content 撐滿 dialog 最大高度（例如 `SizedBox(height: double.infinity, ...)` 放在 AlertDialog 的 Flexible 內），以測試確認預覽框高度 > 0。`stacked = isCompactLayout(context) && phoneOrientationOf(context) != PhoneOrientation.landscape`：stacked 時 `Column[Expanded(preview), settings]`；否則 `Row[Expanded(preview), SizedBox(width: 280, child: SingleChildScrollView(settings))]`，間距 `AppSpacing.l`。設定區沿用現有 `SegmentedButton` 與 `SwitchListTile`。
  - 按鈕：`png = _cache[_options]`；`png == null` 時三個動作按鈕 `onPressed: null`；按下時 `pop((png: png, options: _options, action: ...))`。
  - 放大：把 `png` 寫到 `(shareImagePreviewTempDirOverride ?? await getTemporaryDirectory())/share_preview_${_sessionId}_${brightness.name}_${showFullUid ? 'full' : 'masked'}.png`（同一 session 同組合已寫過就不重寫），呼叫 `showZoomableImageOverlay(context, imageFile:, suggestedFileName: widget.suggestedName, maxDecodeWidth:, maxDecodeHeight: 8192)`。寫檔失敗記 `warning` 並略過放大。`dispose` 時 best-effort 刪除本 session 寫出的檔案（`unawaited`、吞錯）。
  - 呼叫端過渡：簽名改了，`generateAndShareImage` 先做最小調整讓它能編譯並可用：`render` closure 每次呼叫都預載＋渲染、在 closure 內 `finally` dispose；選擇後以 `selection.png` 呼叫 `deliverShareImage`，不再開生成中視窗。Task 5 會把它換成正式版本。
- [ ] **Step 4: 執行** `fvm flutter analyze` 與 `fvm flutter test`，預期全綠。
- [ ] **Step 5: Commit**：`feat(share): show live preview in share image dialog`。

### Task 5: helper 改用預覽 PNG，移除生成中視窗

**Files:**
- Modify: `lib/widgets/share/share_image_helper.dart`（`generateAndShareImage`）
- Delete: `lib/widgets/dialogs/share_progress_dialog.dart`、`test/widgets/dialogs/share_progress_dialog_test.dart`
- Modify: 31 個 `lib/l10n/app_*.arb`（刪 `shareImageGenerating`）
- Test: `test/widgets/share/share_image_helper_test.dart`（新建）

**Interfaces:**
- Consumes: Task 4 `showShareImageDialog(..., render:, suggestedName:)`、`ShareImageRenderer`、`ShareImageSelection`。
- Produces: `generateAndShareImage` 簽名不變（overview／banner 頁不動）；新增測試 seam `@visibleForTesting Future<Map<int, ui.Image>> Function(Iterable<GachaRecord> records)? shareImagePreloadOverride;`（比照原神版同名 seam）。

- [ ] **Step 1: 寫失敗測試**（以 `shareImagePreloadOverride` 計數並回傳空 map；用 `t.runAsync` 推進真實渲染，比照原神 `share_image_progress_test.dart` 的 `_pumpUntil`）
  - `preloads once across multiple renders`：開視窗、切到淺色、兩張都產生完成 → preload 被呼叫 1 次。
  - `preload failure can be retried`：第一次 preload 拋錯 → 預覽顯示重試；點重試 → preload 再被呼叫且成功顯示預覽。
  - `closing mid-render disposes after render completes`：preload 回傳由 Completer 控制的 future，pending 時關視窗 → 尚未 dispose；complete 後渲染結束、無例外。
  - `action delivers preview png without re-rendering`：產生完成後按複製（mock 剪貼簿 channel）→ 渲染總次數仍為 1，畫面不出現任何進度視窗。
- [ ] **Step 2: 執行**，預期 FAIL。
- [ ] **Step 3: 實作** `generateAndShareImage`：
  - 讀 `brightness`、`locale`、`container`、`itemImageIndex`、`cacheDir` 後直接開視窗。
  - `render` closure：lazy 載入 `({ui.Image icon, Map<int, ui.Image> preloaded})`，以 `Future` memo 保存，失敗時把 memo 清掉以便重試；每次呼叫記錄 `Stopwatch`，成功 `_log.info('preview rendered brightness=... showFullUid=... ms=... bytes=...')`，失敗 `_log.warning('preview render failed brightness=... showFullUid=...', e, st)` 後 rethrow；把正在跑的 future 存到 `inFlight`。
  - 視窗回傳後 `finally`：`await inFlight`（吞錯）再 dispose icon 與 `disposePreloadedItemImages`。
  - 有選擇時 `_log.info('share action=... brightness=... showFullUid=...')`，`deliverShareImage(png: selection.png, ...)`，外層 try/catch 失敗時顯示 `shareImageFailed`（保留現有錯誤處理）。
  - 刪除 `share_progress_dialog.dart` 及其測試、`unawaited` import；31 個 ARB 刪 `shareImageGenerating`，`fvm flutter gen-l10n`。
- [ ] **Step 4: 執行** `fvm flutter analyze` 與 `fvm flutter test`，預期全綠。
- [ ] **Step 5: Commit**：`feat(share): deliver preview png directly and drop progress dialog`。

### Task 6: 鳴潮版實機驗證

- [ ] **Step 1:** Windows `fvm flutter run -d windows`：總覽與卡池頁各開一次分享圖，確認深／淺切換、UID 切換、切回秒出、放大檢視可縮放、儲存與複製結果正確；記錄 log 內 `preview rendered ... ms=` 的實際耗時。
- [ ] **Step 2:** Android 模擬器直向與橫向各跑一次同樣流程，加測「分享」與長按放大圖選單；確認無溢出、放大不空白。
- [ ] **Step 3:** 視窗縮到很窄的桌面視窗（< compact 斷點）確認走上下排版且不溢出。
- [ ] **Step 4:** 如有修正，比照前述 commit 規則提交。

---

## 原神版（`E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`）

在原神 repo 從 `master` 開 `feat/share-image-live-preview`，把 spec 與本計畫複製到同路徑後，依序重做 Task 1–6，差異如下：

| 項目 | 原神版差異 |
|------|------------|
| 套件名 | `genshin_impact_wish_gacha_analyzer` |
| 預載 | `preloadHoYoWikiImages`／`disposePreloadedHoYoWikiImages`／`PreloadedHoYoWikiImages`，map 型別 `Map<String, ui.Image>`；`shareImagePreloadOverride` 已存在，直接用 |
| 剪貼簿 | `copyImageToClipboard`（`deliverShareImage` 已處理，不用改） |
| 視窗字串 | 複製／儲存按鈕用 `shareImageActionCopy`／`shareImageActionSave`（沿用，不改 key） |
| 生成中視窗 | **只刪 `showShareProgressDialog`**；`showBlockingProgressDialog` 與 `CloseProgressDialog` 仍被 `settings_page.dart:975` 使用，保留並保留其測試（只移除測試中 `showShareProgressDialog` 的案例） |
| 舊流程測試 | `test/widgets/share/share_image_progress_test.dart` 改寫為 Task 5 的 helper 測試（檔名改 `share_image_helper_test.dart`） |
| Task 6 | 原神版同樣 Windows＋Android 直橫向實跑 |

- [ ] **Step 1:** 開分支、複製 spec 與計畫。
- [ ] **Step 2–7:** 依表格差異完成 Task 1–6，每個 Task 各自 commit（訊息同鳴潮版）。
