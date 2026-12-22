import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/pages/settings_page.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_language_converter.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_storage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_capture.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/settings.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import '../helpers/no_game_dir.dart';

/// 不攔截任何封包的測試替身，避免 [SettingsPage] bootstrap 觸發真實 capture。
class _NullCapture implements GachaCapture {
  @override
  CaptureSession start() =>
      CaptureSession(result: Future.value(null), cancel: () async {});
}

/// [unifyDataLanguage] 固定回傳 [result] 的 repository 替身。
class _UnifyRepo extends GachaRepository {
  /// 建立替身。
  _UnifyRepo(this.result);

  /// 固定的轉換結果。
  final LangConvertResult result;

  @override
  Future<LangConvertResult> unifyDataLanguage() async => result;
}

/// 建立並預熱 [ProviderContainer]（含所有 SettingsPage 所需 override）。
///
/// 必須在 [WidgetTester.runAsync] 裡呼叫，以跳出 FakeAsync 讓 File I/O 正常完成。
Future<ProviderContainer> _setupContainer(
  Directory tempDir, {
  LangConvertResult? unifyResult,
}) async {
  final container = ProviderContainer(
    overrides: [
      gachaStorageProvider.overrideWithValue(GachaStorage(tempDir)),
      noGameDirOverride,
      if (unifyResult != null)
        gachaRepositoryProvider.overrideWith(() => _UnifyRepo(unifyResult)),
      gachaCaptureProvider.overrideWithValue(_NullCapture()),
      cancellableHttpClientFactoryProvider.overrideWithValue(
        () => CancellableHttpClient(
          client: MockClient((_) async => http.Response('{}', 200)),
          cancel: () {},
        ),
      ),
      hoyowikiIndexStorageProvider.overrideWithValue(
        HoYoWikiIndexStorage(tempDir),
      ),
      hoyowikiCacheDirProvider.overrideWithValue(tempDir),
      appVersionProvider.overrideWithValue('0.0.0-test'),
    ],
  );
  await container.read(settingsProvider.notifier).waitForLoad();
  await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return container;
}

Widget _wrap(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh', 'Hant'),
    theme: buildDarkTheme(),
    home: const Scaffold(body: SettingsPage()),
  ),
);

void main() {
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('settings_data_lang_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  testWidgets('dropdown lists unset + 15 options and selection persists', (
    tester,
  ) async {
    late ProviderContainer container;
    await tester.runAsync(() async {
      container = await _setupContainer(tempDir);
    });
    addTearDown(container.dispose);

    await tester.pumpWidget(_wrap(container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final dropdown = find.byType(DropdownButtonFormField<String?>);
    expect(dropdown, findsOneWidget);

    await tester.scrollUntilVisible(
      dropdown,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).dataLanguage, isNull);

    await tester.tap(find.text('日本語').last);
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).dataLanguage, 'ja-jp');
  });

  for (final (name, result, showsDone, showsPartial, showsFailed) in [
    (
      'success',
      const LangConvertResult(converted: 3, accounts: 2),
      true,
      false,
      false,
    ),
    (
      'partial failure',
      const LangConvertResult(converted: 3, accounts: 2, failedAccounts: 1),
      true,
      true,
      false,
    ),
    (
      'total failure',
      const LangConvertResult(accounts: 2, failedAccounts: 2),
      false,
      false,
      true,
    ),
  ]) {
    testWidgets('unify reports $name', (tester) async {
      SharedPreferences.setMockInitialValues({'pref.dataLanguage': 'en-us'});
      late ProviderContainer container;
      await tester.runAsync(() async {
        container = await _setupContainer(tempDir, unifyResult: result);
      });
      addTearDown(container.dispose);
      await tester.pumpWidget(_wrap(container));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final l = await AppLocalizations.delegate.load(
        const Locale('zh', 'Hant'),
      );
      final button = find.text(l.settingsDataLanguageUnify);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      Finder has(String s) => find.textContaining(s);
      expect(
        has(l.settingsDataLanguageUnifyDone(3, 0)),
        showsDone ? findsOneWidget : findsNothing,
      );
      expect(
        has(l.settingsDataLanguageUnifyPartialFailed(1)),
        showsPartial ? findsOneWidget : findsNothing,
      );
      expect(
        find.text(l.settingsDataLanguageUnifyFailed),
        showsFailed ? findsOneWidget : findsNothing,
      );
    });
  }
}
