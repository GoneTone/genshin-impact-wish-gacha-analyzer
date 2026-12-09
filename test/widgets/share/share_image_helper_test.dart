import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/gacha_record.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/file_access.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/share/share_image_helper.dart';

import '../../helpers/native_ad_fakes.dart' show EmptyHoYoWikiIndex;

/// 記錄開過幾個 dialog（[PopupRoute]）的 observer。
class _DialogCounter extends NavigatorObserver {
  /// 開過的 dialog 數。
  int pushes = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) pushes++;
  }
}

/// 以真實 event loop 推進非同步工作（icon 解碼、離屏渲染），直到 [done] 成立。
Future<void> _pumpUntil(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 500 && !done(); i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
  }
  expect(done(), isTrue);
}

void main() {
  late AppLocalizations l;
  late _DialogCounter dialogs;

  /// [generateAndShareImage] 是否已結束。
  late bool flowDone;

  /// [buildCard] 被呼叫的次數（等於實際渲染次數）。
  late int renders;

  setUp(() async {
    l = await AppLocalizations.delegate.load(const Locale('zh'));
    dialogs = _DialogCounter();
    flowDone = false;
    renders = 0;
  });

  tearDown(() {
    shareImagePreloadOverride = null;
    resetFileAccessSeams();
  });

  /// 掛上觸發 [generateAndShareImage] 的按鈕並按下，等開場動畫跑完
  /// （渲染尚未完成，不可 pumpAndSettle）。
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          isAndroidProvider.overrideWithValue(false),
          hoyowikiIndexProvider.overrideWith(EmptyHoYoWikiIndex.new),
          hoyowikiCacheDirProvider.overrideWithValue(Directory.systemTemp),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          navigatorObservers: [dialogs],
          home: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => generateAndShareImage(
                context: ctx,
                l: AppLocalizations.of(ctx)!,
                suggestedName: 'card.png',
                recordsForPreload: const <GachaRecord>[],
                buildCard: (icon, options) {
                  // 渲染時圖片若已被釋放即為 use-after-dispose。
                  expect(icon.debugDisposed, isFalse);
                  renders++;
                  return const SizedBox(height: 10);
                },
              ).then((_) => flowDone = true),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  /// 目前選項的預覽是否已產生（複製按鈕可按）。
  bool previewReady(WidgetTester t) =>
      t
          .widget<TextButton>(
            find.widgetWithText(TextButton, l.shareImageActionCopy),
          )
          .onPressed !=
      null;

  /// 按取消關閉視窗並等流程結束。
  Future<void> cancelAndFinish(WidgetTester t) async {
    await t.tap(find.text(l.actionCancel));
    await _pumpUntil(t, () => flowDone);
  }

  testWidgets('preloads once across multiple renders', (t) async {
    var preloads = 0;
    shareImagePreloadOverride = (_) async {
      preloads++;
      return <String, ui.Image>{};
    };
    await open(t);
    await _pumpUntil(t, () => previewReady(t));

    await t.tap(find.text(l.shareImageThemeLight));
    await t.pump();
    await _pumpUntil(t, () => renders == 2 && previewReady(t));

    expect(preloads, 1);
    await cancelAndFinish(t);
  });

  testWidgets('preload failure can be retried', (t) async {
    var preloads = 0;
    shareImagePreloadOverride = (_) async {
      preloads++;
      if (preloads == 1) throw StateError('boom');
      return <String, ui.Image>{};
    };
    await open(t);
    await _pumpUntil(t, () => find.text(l.actionRetry).evaluate().isNotEmpty);

    await t.tap(find.text(l.actionRetry));
    await t.pump();
    await _pumpUntil(t, () => previewReady(t));

    expect(preloads, 2);
    expect(renders, 1);
    await cancelAndFinish(t);
  });

  testWidgets('closing mid-render disposes after render completes', (t) async {
    final image = await t.runAsync(() => createTestImage(width: 1, height: 1));
    final preload = Completer<Map<String, ui.Image>>();
    final warnings = <String>[];
    final sub = Logger.root.onRecord
        .where((r) => r.level >= Level.WARNING)
        .listen((r) => warnings.add(r.message));
    addTearDown(sub.cancel);
    var preloads = 0;
    shareImagePreloadOverride = (_) {
      preloads++;
      return preload.future;
    };
    await open(t);
    await _pumpUntil(t, () => preloads == 1);

    // 渲染中改選項再取消：關閉動畫期間 dialog 仍 mounted，不可再開新渲染。
    await t.tap(find.text(l.shareImageThemeLight));
    await t.pump();
    await t.tap(find.text(l.actionCancel));
    await t.pump();

    // 取消後流程立即結束（呼叫端的按鈕不再轉圈），圖片則等渲染完才釋放。
    expect(flowDone, isTrue);
    expect(image!.debugDisposed, isFalse);

    preload.complete({'1': image});
    await _pumpUntil(t, () => image.debugDisposed);

    // 退場動畫期間不排下一張、不變成失敗狀態，也不記假的失敗。
    expect(find.text(l.actionRetry), findsNothing);
    expect(warnings, isEmpty);
    await t.pumpAndSettle();

    expect(renders, 1);
    expect(preloads, 1);
    expect(image.debugDisposed, isTrue);
  });

  testWidgets('action delivers preview png without re-rendering', (t) async {
    final image = await t.runAsync(() => createTestImage(width: 1, height: 1));
    shareImagePreloadOverride = (_) async => {'1': image!};
    Uint8List? copied;
    imageClipboardWriter = (png, {required isGif, filePath}) async {
      copied = png;
      return true;
    };
    await open(t);
    await _pumpUntil(t, () => previewReady(t));

    await t.tap(find.text(l.shareImageActionCopy));
    await _pumpUntil(
      t,
      () => find.text(l.shareImageCopiedOnly).evaluate().isNotEmpty,
    );

    expect(renders, 1);
    expect(copied, isNotNull);
    // PNG 檔頭。
    expect(copied!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    // 只開過分享圖視窗與結果視窗，沒有額外的進度視窗。
    expect(dialogs.pushes, 2);

    await t.pumpAndSettle();
    await t.tap(find.text(l.actionClose));
    await _pumpUntil(t, () => flowDone);
    await _pumpUntil(t, () => image!.debugDisposed);
  });

  testWidgets('delivery does not wait for an unrelated in-flight render', (
    t,
  ) async {
    final image = await t.runAsync(() => createTestImage(width: 1, height: 1));
    shareImagePreloadOverride = (_) async => {'1': image!};
    Uint8List? copied;
    imageClipboardWriter = (png, {required isGif, filePath}) async {
      copied = png;
      return true;
    };
    await open(t);
    await _pumpUntil(t, () => previewReady(t));

    // 切到淺色開始渲染，再切回已有預覽的深色並複製；只 pump 不跑真實 event loop，
    // 淺色那張渲染不會完成。
    await t.tap(find.text(l.shareImageThemeLight));
    await t.pump();
    await t.tap(find.text(l.shareImageThemeDark));
    await t.pump();
    await t.tap(find.text(l.shareImageActionCopy));
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }

    expect(renders, 2);
    expect(copied, isNotNull);
    // 淺色渲染還在用圖片，不可先釋放。
    expect(image!.debugDisposed, isFalse);

    await _pumpUntil(
      t,
      () => find.text(l.shareImageCopiedOnly).evaluate().isNotEmpty,
    );
    await t.pumpAndSettle();
    await t.tap(find.text(l.actionClose));
    await _pumpUntil(t, () => flowDone);
    // 釋放在背景等淺色渲染跑完。
    await _pumpUntil(t, () => image.debugDisposed);
  });
}
