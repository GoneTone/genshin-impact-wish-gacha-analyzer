import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/pages/settings_page.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/cancellable_http_client.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_storage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_capture.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/review_prompt.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/play_review.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/settings.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import '../helpers/no_game_dir.dart';

/// 空 [GachaCapture] 替身，避免測試啟動真實 MITM session。
class _NullCapture implements GachaCapture {
  @override
  CaptureSession start() =>
      CaptureSession(result: Future.value(null), cancel: () async {});
}

/// 記錄 [openStoreListing] 呼叫次數的評分替身。
class _Prompt extends ReviewPrompt {
  /// 建立替身。
  _Prompt() : super(gateway: _NoGateway(), isAndroid: true);

  /// [openStoreListing] 被呼叫的次數。
  int opens = 0;

  @override
  Future<void> openStoreListing() async => opens++;
}

/// 不該被呼叫的 [ReviewGateway]。
class _NoGateway implements ReviewGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('unexpected gateway call');
}

/// 啟動測試用 [ProviderContainer]，覆寫 SettingsPage 所需依賴並完成 bootstrap。
Future<ProviderContainer> _setupContainer({
  required GachaStorage storage,
  required Directory tempDir,
  List<Override> extraOverrides = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      gachaStorageProvider.overrideWithValue(storage),
      noGameDirOverride,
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
      ...extraOverrides,
    ],
  );
  await container.read(settingsProvider.notifier).waitForLoad();
  await container.read(gachaRepositoryProvider.notifier).waitForBootstrap();
  await Future<void>.delayed(const Duration(milliseconds: 50));
  return container;
}

/// 將 [SettingsPage] 包進 [MaterialApp] 與 [UncontrolledProviderScope]，
/// 套用測試所需的 i18n delegates 與英文語系。
Widget _wrap(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: buildDarkTheme(),
    home: const Scaffold(body: SettingsPage()),
  ),
);

void main() {
  const rateKey = ValueKey('settings.rateOnPlayButton');
  late Directory tempDir;
  late _Prompt prompt;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempDir = await Directory.systemTemp.createTemp('settings_rate_');
    prompt = _Prompt();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  /// 以 [size] 與 [android] 載入設定頁並捲到評分按鈕所在的「關於」區塊。
  Future<void> pumpSettingsPage(
    WidgetTester tester, {
    required bool android,
    Size size = const Size(1200, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer container;
    await tester.runAsync(() async {
      container = await _setupContainer(
        storage: GachaStorage(tempDir),
        tempDir: tempDir,
        extraOverrides: [
          isAndroidProvider.overrideWithValue(android),
          reviewPromptProvider.overrideWithValue(prompt),
        ],
      );
    });
    addTearDown(container.dispose);
    await tester.pumpWidget(_wrap(container));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.text('Check for updates'));
    await tester.pump();
  }

  /// 包住 [text] 的按鈕範圍。
  Rect buttonRect(WidgetTester tester, String text) => tester.getRect(
    find.ancestor(
      of: find.text(text),
      matching: find.byWidgetPredicate((w) => w is OutlinedButton),
    ),
  );

  for (final (name, size) in [
    ('desktop', const Size(1200, 900)),
    ('phone portrait', const Size(360, 800)),
  ]) {
    testWidgets(
      'Android: rate button sits on its own row below the check-update '
      'button ($name)',
      (tester) async {
        await pumpSettingsPage(tester, android: true, size: size);
        expect(find.byKey(rateKey), findsOneWidget);
        final rate = tester.getRect(find.byKey(rateKey));
        final check = buttonRect(tester, 'Check for updates');
        expect(rate.top, greaterThanOrEqualTo(check.bottom));
        expect(rate.left, tester.getRect(find.text('Version 0.0.0-test')).left);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('tap opens store listing', (tester) async {
    await pumpSettingsPage(tester, android: true);
    await tester.ensureVisible(find.byKey(rateKey));
    await tester.tap(find.byKey(rateKey));
    await tester.pump();
    expect(prompt.opens, 1);
  });

  testWidgets('non-Android: no rate button', (tester) async {
    await pumpSettingsPage(tester, android: false);
    expect(find.byKey(rateKey), findsNothing);
  });
}
