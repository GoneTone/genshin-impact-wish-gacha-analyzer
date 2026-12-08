import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/share_image_options.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/share_image_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/zoomable_image_overlay.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/share/share_image_preview.dart';

/// 1×1 PNG 的 base64；每次 [_png] 解出一份新的 bytes，可用 `same` 區分不同次渲染。
const _onePxPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

/// 產生一份新的 1×1 PNG bytes。
Uint8List _png() => base64Decode(_onePxPngBase64);

/// 假渲染函式：記錄每次呼叫的選項，回傳由測試控制完成時機的 [Completer]。
class _FakeRenderer {
  /// 依呼叫順序記錄的選項。
  final calls = <ShareImageOptions>[];

  /// 與 [calls] 一一對應的 completer。
  final completers = <Completer<Uint8List>>[];

  /// 給 dialog 的渲染函式。
  Future<Uint8List> call(ShareImageOptions options) {
    calls.add(options);
    final c = Completer<Uint8List>();
    completers.add(c);
    return c.future;
  }
}

/// 包一個按鈕開啟 dialog，把回傳寫進 [onResult]。
Widget _host(
  _FakeRenderer render,
  void Function(ShareImageSelection? r) onResult, {
  bool android = false,
  Locale locale = const Locale('zh'),
}) {
  return ProviderScope(
    overrides: [isAndroidProvider.overrideWithValue(android)],
    child: MaterialApp(
      theme: buildDarkTheme(),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                onResult(
                  await showShareImageDialog(
                    ctx,
                    initialBrightness: Brightness.dark,
                    render: render.call,
                    suggestedName: 'share.png',
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

/// 開啟 dialog 並等開場動畫跑完（渲染尚未完成，不可 pumpAndSettle）。
Future<void> _open(WidgetTester t) async {
  await t.tap(find.text('open'));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

/// 完成第 [i] 次渲染並重建畫面。
Future<void> _complete(WidgetTester t, _FakeRenderer r, int i, Uint8List png) {
  r.completers[i].complete(png);
  return t.pump();
}

/// 取得 [label] 文字所在按鈕的 onPressed。
VoidCallback? _onPressedOf(WidgetTester t, String label) => t
    .widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    )
    .onPressed;

/// 交錯真實等待與 pump，直到 [done] 成立（寫檔／刪檔是真實 I/O）。
Future<void> _pumpUntil(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump();
  }
  expect(done(), isTrue);
}

/// 等放大檢視出現並解碼完圖片；檔案讀取未完成前關閉會讓暫存檔刪不掉。
Future<void> _pumpUntilOverlayLoaded(WidgetTester t) => _pumpUntil(
  t,
  () => t
      .widgetList<RawImage>(
        find.descendant(
          of: find.byType(ZoomableImageOverlay),
          matching: find.byType(RawImage),
        ),
      )
      .any((w) => w.image != null),
);

/// 繁中字串。
final _l = lookupAppLocalizations(const Locale('zh'));

void main() {
  testWidgets('renders initial options once on open', (t) async {
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);

    expect(r.calls, [
      const ShareImageOptions(brightness: Brightness.dark, showFullUid: false),
    ]);
  });

  testWidgets('actions disabled while pending, enabled when ready', (t) async {
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);

    expect(_onPressedOf(t, _l.shareImageActionSave), isNull);
    expect(_onPressedOf(t, _l.shareImageActionCopy), isNull);
    expect(_onPressedOf(t, _l.actionCancel), isNotNull);

    await _complete(t, r, 0, _png());
    expect(_onPressedOf(t, _l.shareImageActionSave), isNotNull);
    expect(_onPressedOf(t, _l.shareImageActionCopy), isNotNull);
  });

  testWidgets('switching to new combo renders, switching back uses cache', (
    t,
  ) async {
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);
    final darkPng = _png();
    await _complete(t, r, 0, darkPng);

    await t.tap(find.text(_l.shareImageThemeLight));
    await t.pump();
    expect(r.calls, hasLength(2));
    expect(r.calls[1].brightness, Brightness.light);
    await _complete(t, r, 1, _png());

    await t.tap(find.text(_l.shareImageThemeDark));
    await t.pump();
    expect(r.calls, hasLength(2));
    expect(find.text(_l.shareImagePreviewGenerating), findsNothing);
    expect(
      t.widget<ShareImagePreview>(find.byType(ShareImagePreview)).png,
      same(darkPng),
    );
    expect(_onPressedOf(t, _l.shareImageActionSave), isNotNull);
  });

  testWidgets('non-current render failure does not show retry', (t) async {
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);

    await t.tap(find.text(_l.shareImageThemeLight));
    await t.pump();
    r.completers[0].completeError(StateError('boom'));
    await t.pump();

    expect(r.calls, hasLength(2));
    expect(r.calls[1].brightness, Brightness.light);
    expect(find.text(_l.shareImagePreviewFailed), findsNothing);
    expect(find.text(_l.actionRetry), findsNothing);
    expect(find.text(_l.shareImagePreviewGenerating), findsOneWidget);

    await _complete(t, r, 1, _png());
    expect(_onPressedOf(t, _l.shareImageActionSave), isNotNull);
  });

  testWidgets('switching during render shows current options', (t) async {
    final r = _FakeRenderer();
    ShareImageSelection? result;
    await t.pumpWidget(_host(r, (v) => result = v));
    await _open(t);

    await t.tap(find.text(_l.shareImageThemeLight));
    await t.pump();
    expect(r.calls, hasLength(1));

    await _complete(t, r, 0, _png());
    expect(r.calls, hasLength(2));
    expect(r.calls[1].brightness, Brightness.light);
    expect(_onPressedOf(t, _l.shareImageActionSave), isNull);
    expect(find.text(_l.shareImagePreviewGenerating), findsOneWidget);

    final lightPng = _png();
    await _complete(t, r, 1, lightPng);
    await t.tap(find.text(_l.shareImageActionSave));
    await t.pumpAndSettle();

    expect(result, isNotNull);
    expect(result!.png, same(lightPng));
    expect(result!.options.brightness, Brightness.light);
    expect(result!.action, ShareImageAction.save);
  });

  testWidgets('failure shows retry and retry re-renders current', (t) async {
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);

    r.completers[0].completeError(StateError('boom'));
    await t.pump();
    expect(find.text(_l.shareImagePreviewFailed), findsOneWidget);
    expect(_onPressedOf(t, _l.shareImageActionSave), isNull);

    await t.tap(find.text(_l.actionRetry));
    await t.pump();
    expect(r.calls, hasLength(2));
    expect(r.calls[1], r.calls[0]);
    expect(find.text(_l.shareImagePreviewFailed), findsNothing);
  });

  testWidgets('UID switch renders combo and save returns its png', (t) async {
    final r = _FakeRenderer();
    ShareImageSelection? result;
    await t.pumpWidget(_host(r, (v) => result = v));
    await _open(t);
    await _complete(t, r, 0, _png());

    await t.tap(find.text(_l.shareImageShowFullUid));
    await t.pump();
    final fullPng = _png();
    await _complete(t, r, 1, fullPng);
    await t.tap(find.text(_l.shareImageActionSave));
    await t.pumpAndSettle();

    expect(r.calls[1].showFullUid, isTrue);
    expect(result!.png, same(fullPng));
    expect(result!.options.showFullUid, isTrue);
    expect(result!.options.brightness, Brightness.dark);
  });

  for (final (action, label, android) in [
    (ShareImageAction.save, _l.shareImageActionSave, false),
    (ShareImageAction.copy, _l.shareImageActionCopy, false),
    (ShareImageAction.share, _l.actionShare, true),
  ]) {
    testWidgets('${action.name} returns current png', (t) async {
      final r = _FakeRenderer();
      ShareImageSelection? result;
      await t.pumpWidget(_host(r, (v) => result = v, android: android));
      await _open(t);
      final png = _png();
      await _complete(t, r, 0, png);

      await t.tap(find.text(label));
      await t.pumpAndSettle();

      expect(result!.action, action);
      expect(result!.png, same(png));
      expect(result!.options, const ShareImageOptions());
    });
  }

  testWidgets('Windows 不顯示「分享」鈕', (t) async {
    await t.pumpWidget(_host(_FakeRenderer(), (_) {}));
    await _open(t);

    expect(find.text(_l.actionShare), findsNothing);
  });

  testWidgets('cancel returns null', (t) async {
    final r = _FakeRenderer();
    ShareImageSelection? result = (
      png: _png(),
      options: const ShareImageOptions(),
      action: ShareImageAction.save,
    );
    await t.pumpWidget(_host(r, (v) => result = v));
    await _open(t);
    await _complete(t, r, 0, _png());

    await t.tap(find.text(_l.actionCancel));
    await t.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('closing while pending does not throw', (t) async {
    final r = _FakeRenderer();
    ShareImageSelection? result = (
      png: _png(),
      options: const ShareImageOptions(),
      action: ShareImageAction.save,
    );
    await t.pumpWidget(_host(r, (v) => result = v));
    await _open(t);

    await t.tap(find.byTooltip(_l.actionClose));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(result, isNull);

    await _complete(t, r, 0, _png());
    expect(t.takeException(), isNull);
  });

  testWidgets('zoom file path is unique per dialog session', (t) async {
    final dir = Directory.systemTemp.createTempSync('share_preview_test');
    shareImagePreviewTempDirOverride = dir;
    addTearDown(() {
      shareImagePreviewTempDirOverride = null;
      dir.deleteSync(recursive: true);
    });

    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));

    /// 放大檢視的 finder。
    final overlay = find.byType(ZoomableImageOverlay);

    /// 開啟設定視窗、完成第 [renderIndex] 次渲染並開啟放大檢視，回傳寫出的暫存檔。
    Future<File> openAndZoom(int renderIndex) async {
      await _open(t);
      await _complete(t, r, renderIndex, _png());
      await t.tap(find.byTooltip(_l.shareImagePreviewZoom));
      await _pumpUntilOverlayLoaded(t);
      await t.pumpAndSettle();
      // 放大檢視另存時會自行補副檔名，建議檔名要去掉 .png。
      expect(
        t.widget<ZoomableImageOverlay>(overlay).suggestedBaseName,
        'share',
      );
      final files = dir.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      return files.single;
    }

    /// 先關放大檢視、再按 ✕ 關設定視窗，並等 [file] 被刪除。
    Future<void> closeAll(File file) async {
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(overlay, findsNothing);
      await t.tap(find.byTooltip(_l.actionClose));
      await t.pumpAndSettle();
      await _pumpUntil(t, () => !file.existsSync());
    }

    final first = await openAndZoom(0);
    await closeAll(first);

    final second = await openAndZoom(1);
    expect(second.path, isNot(first.path));
    await closeAll(second);
  });

  testWidgets('double tap on zoom opens a single overlay', (t) async {
    final dir = Directory.systemTemp.createTempSync('share_preview_test');
    shareImagePreviewTempDirOverride = dir;
    addTearDown(() {
      shareImagePreviewTempDirOverride = null;
      dir.deleteSync(recursive: true);
    });
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);
    await _complete(t, r, 0, _png());

    final zoom = find.byTooltip(_l.shareImagePreviewZoom);
    await t.tap(zoom);
    await t.tap(zoom);
    final overlay = find.byType(ZoomableImageOverlay);
    await _pumpUntilOverlayLoaded(t);
    await t.pumpAndSettle();
    expect(overlay, findsOneWidget);

    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip(_l.actionClose));
    await t.pumpAndSettle();
    await _pumpUntil(t, () => dir.listSync().isEmpty);
  });

  testWidgets('zoom overlay hides image actions', (t) async {
    final dir = Directory.systemTemp.createTempSync('share_preview_test');
    shareImagePreviewTempDirOverride = dir;
    addTearDown(() {
      shareImagePreviewTempDirOverride = null;
      dir.deleteSync(recursive: true);
    });
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);
    await _complete(t, r, 0, _png());

    await t.tap(find.byTooltip(_l.shareImagePreviewZoom));
    await _pumpUntilOverlayLoaded(t);
    await t.pumpAndSettle();
    expect(
      t
          .widget<ZoomableImageOverlay>(find.byType(ZoomableImageOverlay))
          .showImageActions,
      isFalse,
    );
    expect(find.byIcon(Icons.more_vert), findsNothing);

    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip(_l.actionClose));
    await t.pumpAndSettle();
    await _pumpUntil(t, () => dir.listSync().isEmpty);
  });

  testWidgets('closing during zoom file write skips overlay and deletes file', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync('share_preview_test');
    shareImagePreviewTempDirOverride = dir;
    addTearDown(() {
      shareImagePreviewTempDirOverride = null;
      dir.deleteSync(recursive: true);
    });
    final r = _FakeRenderer();
    await t.pumpWidget(_host(r, (_) {}));
    await _open(t);
    await _complete(t, r, 0, _png());

    // 寫檔是真實 I/O；按下放大後立刻按 ✕，只 pump 不推進時間，視窗停在退場動畫中。
    await t.tap(find.byTooltip(_l.shareImagePreviewZoom));
    await t.tap(find.byTooltip(_l.actionClose));
    for (var i = 0; i < 15; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }

    // 時間沒推進、視窗還沒 dispose，檔案只會是放大流程自己刪掉的。
    await _pumpUntil(t, () => dir.listSync().isEmpty);
    expect(find.byType(ZoomableImageOverlay), findsNothing);
    await t.pumpAndSettle();
  });

  group('layout', () {
    /// 開啟 dialog 並以指定實體尺寸完成首次渲染前的版面。
    Future<void> pumpAt(WidgetTester t, Size size, {Locale? locale}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        _host(
          _FakeRenderer(),
          (_) {},
          android: defaultTargetPlatform == TargetPlatform.android,
          locale: locale ?? const Locale('zh'),
        ),
      );
      await _open(t);
    }

    /// 預覽框在主題選擇器左邊、兩者頂端大致對齊。
    void expectSideBySide(WidgetTester t) {
      final preview = t.getRect(find.byType(ShareImagePreview));
      final theme = t.getRect(find.byType(SegmentedButton<Brightness>));
      expect(preview.left, lessThan(theme.left));
      expect((preview.top - theme.top).abs(), lessThan(100));
      expect(preview.height, greaterThan(0));
    }

    /// 手機：複製、分享為圖示鈕、儲存為帶圖示的 FilledButton，三者同一行。
    void expectPhoneActionsInOneRow(
      WidgetTester t,
      AppLocalizations l, {
      required bool android,
    }) {
      final copy = find.widgetWithIcon(IconButton, Icons.copy);
      final share = find.widgetWithIcon(IconButton, Icons.share);
      final save = find.widgetWithIcon(FilledButton, Icons.save_alt);
      expect(t.widget<IconButton>(copy).tooltip, l.shareImageActionCopy);
      expect(save, findsOneWidget);
      expect(find.text(l.actionCancel), findsNothing);
      expect(find.text(l.shareImageActionCopy), findsNothing);
      final ys = [copy, save, if (android) share].map((f) => t.getCenter(f).dy);
      if (android) {
        expect(t.widget<IconButton>(share).tooltip, l.actionShare);
      } else {
        expect(share, findsNothing);
      }
      expect(ys.toSet(), hasLength(1));
      final label = find.descendant(
        of: save,
        matching: find.text(l.shareImageActionSave),
      );
      expect(t.widget<Text>(label).overflow, isNot(TextOverflow.ellipsis));
      expect(
        find.descendant(of: save, matching: find.byType(FittedBox)),
        findsOneWidget,
      );
      expect(
        t.getRect(save).expandToInclude(t.getRect(label)),
        t.getRect(save),
      );
    }

    for (final locale in const [Locale('zh'), Locale('en')]) {
      testWidgets(
        'desktop keeps text actions with icons and cancel in $locale',
        (t) async {
          await pumpAt(t, const Size(1280, 800), locale: locale);
          final l = lookupAppLocalizations(locale);
          expect(
            find.widgetWithText(TextButton, l.actionCancel),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.widgetWithText(TextButton, l.shareImageActionCopy),
              matching: find.byIcon(Icons.copy),
            ),
            findsOneWidget,
          );
          expect(find.text(l.actionShare), findsNothing);
          expect(
            find.descendant(
              of: find.widgetWithText(FilledButton, l.shareImageActionSave),
              matching: find.byIcon(Icons.save_alt),
            ),
            findsOneWidget,
          );
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );
    }

    testWidgets('actions re-fit when text scale grows while open', (t) async {
      await pumpAt(t, const Size(1280, 800), locale: const Locale('en'));
      final l = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l.actionCancel), findsOneWidget);

      t.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pump();

      expect(t.takeException(), isNull);
      expect(find.text(l.actionCancel), findsNothing);
      expect(find.widgetWithIcon(IconButton, Icons.copy), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('narrow desktop falls back to icon actions in one row', (
      t,
    ) async {
      await pumpAt(t, const Size(640, 800), locale: const Locale('en'));
      expect(t.takeException(), isNull);
      expectPhoneActionsInOneRow(
        t,
        lookupAppLocalizations(const Locale('en')),
        android: false,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('android tablet uses text actions with share icon', (t) async {
      await pumpAt(t, const Size(1280, 800));
      expect(find.widgetWithText(TextButton, _l.actionCancel), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(TextButton, _l.actionShare),
          matching: find.byIcon(Icons.share),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithIcon(IconButton, Icons.copy), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final size in const [Size(390, 844), Size(844, 390)]) {
      testWidgets('phone $size actions are icon buttons in one row', (t) async {
        await pumpAt(t, size);
        expectPhoneActionsInOneRow(t, _l, android: true);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    for (final locale in const [
      Locale('zh', 'Hant'),
      Locale('en'),
      Locale('de'),
      Locale('fr'),
      Locale('ru'),
    ]) {
      testWidgets('phone portrait one-row actions in $locale', (t) async {
        await pumpAt(t, const Size(390, 844), locale: locale);
        expectPhoneActionsInOneRow(
          t,
          lookupAppLocalizations(locale),
          android: true,
        );
        expect(t.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('desktop lays preview left of settings', (t) async {
      await pumpAt(t, const Size(1280, 800));
      expect(t.takeException(), isNull);
      expectSideBySide(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('phone portrait stacks preview above settings', (t) async {
      await pumpAt(t, const Size(390, 844));
      expect(t.takeException(), isNull);
      final preview = t.getRect(find.byType(ShareImagePreview));
      final theme = t.getRect(find.byType(SegmentedButton<Brightness>));
      expect(preview.bottom, lessThanOrEqualTo(theme.top));
      expect(preview.height, greaterThan(0));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('phone landscape lays side by side', (t) async {
      await pumpAt(t, const Size(844, 390));
      expect(t.takeException(), isNull);
      expectSideBySide(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('preview size stays stable from pending to ready', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final r = _FakeRenderer();
      await t.pumpWidget(_host(r, (_) {}));
      await _open(t);
      final pending = t.getSize(find.byType(ShareImagePreview));
      await _complete(t, r, 0, _png());
      expect(t.getSize(find.byType(ShareImagePreview)), pending);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    for (final (platform, size) in const [
      (TargetPlatform.windows, Size(1280, 800)),
      (TargetPlatform.android, Size(390, 844)),
      (TargetPlatform.android, Size(844, 390)),
      (TargetPlatform.android, Size(360, 800)),
      (TargetPlatform.android, Size(800, 360)),
      // 平板直向與較窄的電腦視窗：文字按鈕列放不下時要改用圖示列，不可疊成多行。
      (TargetPlatform.android, Size(800, 1280)),
      (TargetPlatform.windows, Size(700, 800)),
      (TargetPlatform.windows, Size(640, 800)),
      // 電腦版最小視窗（kMinWindowSize）會走上下堆疊。
      (TargetPlatform.windows, Size(360, 450)),
    ]) {
      for (final locale in const [
        Locale('zh', 'Hant'),
        Locale('en'),
        Locale('fr'),
        Locale('de'),
        Locale('ru'),
        Locale('uk'),
        Locale('ja'),
      ]) {
        testWidgets('share image dialog fits $size in $locale', (t) async {
          await pumpAt(t, size, locale: locale);

          final l = lookupAppLocalizations(locale);
          final android = platform == TargetPlatform.android;
          expect(t.takeException(), isNull);
          expect(find.text(l.shareImageActionSave), findsOneWidget);
          final phone = (android ? size.shortestSide : size.width) < 600;
          expect(
            t.getSize(find.byType(ShareImagePreview)).height,
            greaterThan(0),
          );
          // 兩種按鈕列都有複製、儲存（Android 另有分享）圖示，且全部在同一行。
          final cancel = find.text(l.actionCancel);
          final ys = [
            find.byIcon(Icons.copy),
            find.byIcon(Icons.save_alt),
            if (android) find.byIcon(Icons.share),
            if (cancel.evaluate().isNotEmpty) cancel,
          ].map((f) => t.getCenter(f).dy.round());
          expect(ys.toSet(), hasLength(1));
          if (phone || cancel.evaluate().isEmpty) {
            expectPhoneActionsInOneRow(t, l, android: android);
          }
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  });
}
