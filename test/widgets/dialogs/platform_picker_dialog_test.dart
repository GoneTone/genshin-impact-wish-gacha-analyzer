import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/importers/paimon_moe_importer.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/importers/uigf_importer.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/platform_import.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/platform_picker_dialog.dart';

import '../../helpers/fake_url_launcher.dart';

// 用 file-level 變數捕捉 dialog 結果（同 accounts_picker_dialog_test.dart 模式）。
PlatformImporter? _result;
bool _completed = false;

/// 開啟平台選擇 dialog；[locale] 預設繁體中文。
Future<void> _open(
  WidgetTester tester, {
  Locale locale = const Locale('zh', 'Hant'),
}) async {
  _result = null;
  _completed = false;
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        theme: buildDarkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  _result = await showPlatformPickerDialog(context: ctx);
                  _completed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// 把測試視窗設為 [size]（邏輯像素），測試結束還原。
void _setSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('lists UIGF and Paimon.moe and returns UIGF on tap', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('選擇匯入來源平台'), findsOneWidget);
    expect(find.text('UIGF'), findsOneWidget);
    expect(find.text('genshin-wish-export 等工具・JSON'), findsOneWidget);
    expect(find.text('Paimon.moe'), findsOneWidget);
    expect(find.text('paimon.moe・Excel'), findsOneWidget);

    await tester.tap(find.text('UIGF'));
    await tester.pumpAndSettle();

    expect(_completed, isTrue);
    expect(_result, isA<UigfImporter>());
  });

  testWidgets('returns Paimon.moe on tap', (tester) async {
    await _open(tester);

    await tester.tap(find.text('Paimon.moe'));
    await tester.pumpAndSettle();

    expect(_completed, isTrue);
    expect(_result, isA<PaimonMoeImporter>());
  });

  testWidgets('shows each platform icon asset', (tester) async {
    await _open(tester);

    for (final importer in kPlatformImporters) {
      expect(
        find.image(AssetImage(importer.iconAsset)),
        findsOneWidget,
        reason: importer.id,
      );
      expect(await rootBundle.load(importer.iconAsset), isNotNull);
    }
  });

  testWidgets('cancel returns null', (tester) async {
    await _open(tester);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(_completed, isTrue);
    expect(_result, isNull);
  });

  for (final size in const [Size(360, 640), Size(640, 360), Size(1280, 800)]) {
    testWidgets('fits without overflow at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _open(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('paimon.moe・Excel'), findsOneWidget);
    });
  }

  testWidgets('request hint opens new issue page and keeps dialog open', (
    tester,
  ) async {
    final launcher = installFakeUrlLauncher();
    await _open(tester);
    expect(find.textContaining('沒有您想要的平台嗎？'), findsOneWidget);

    await tester.tap(find.text('建立 Issue 告訴我們'));
    await tester.pumpAndSettle();

    expect(launcher.launched, [
      'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/issues/new/choose',
    ]);
    expect(find.text('選擇匯入來源平台'), findsOneWidget);
    expect(_completed, isFalse);
  });

  testWidgets('request link logs a warning when no browser can open it', (
    tester,
  ) async {
    final launcher = installFakeUrlLauncher()..launchResult = false;
    final records = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(sub.cancel);
    await _open(tester);

    await tester.tap(find.byIcon(Icons.open_in_new));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(launcher.launched, hasLength(1));
    expect(
      records.where(
        (r) => r.loggerName == 'ui.link' && r.level == Level.WARNING,
      ),
      hasLength(1),
    );
    expect(find.text('選擇匯入來源平台'), findsOneWidget);
  });

  testWidgets('hint icon stays on the first line with long hint text', (
    tester,
  ) async {
    _setSurface(tester, const Size(360, 800));
    await _open(tester, locale: const Locale('de'));
    final icon = tester.getRect(find.byIcon(Icons.help_outline));
    final hint = tester.getRect(
      find.textContaining('Plattform nicht dabei', findRichText: true),
    );
    expect(icon.top, lessThan(hint.top + hint.height / 2));
    expect(icon.bottom, greaterThan(hint.top));
  });

  for (final (name, size, locale) in [
    ('phone portrait', const Size(360, 800), const Locale('zh', 'Hant')),
    ('phone portrait de', const Size(360, 800), const Locale('de')),
    ('phone landscape', const Size(800, 360), const Locale('zh', 'Hant')),
    ('desktop', const Size(1280, 800), const Locale('zh', 'Hant')),
  ]) {
    testWidgets('request hint fits without overflow: $name', (tester) async {
      _setSurface(tester, size);
      await _open(tester, locale: locale);
      final link = find.byIcon(Icons.open_in_new);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      expect(link, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
