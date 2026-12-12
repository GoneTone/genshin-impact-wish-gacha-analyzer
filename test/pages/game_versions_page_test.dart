import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/pages/game_versions_page.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/sister_apps.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';

import '../helpers/fake_url_launcher.dart';

/// 可控的 [SisterApps] 替身：每次偵測取 [nextInstalled] 的結果，開啟回 [openResult]。
class _FakeApps extends SisterApps {
  /// 建立替身。
  _FakeApps() : super(isAndroid: false);

  /// 下一次偵測要回傳的結果（每次偵測都會呼叫一次）。
  Future<bool> Function() nextInstalled = () async => true;

  /// 已安裝時回報的版本號。
  String? installedVersion;

  /// [open] 的回傳值。
  bool openResult = true;

  /// 設定時 [open] 改等這個 Completer（模擬啟動還沒回來）。
  Completer<bool>? pendingOpen;

  /// 偵測次數。
  int checks = 0;

  /// 被開啟的版本。
  final opened = <GameVersion>[];

  @override
  Future<InstallStatus> installStatus(GameVersion v) async {
    checks++;
    final installed = await nextInstalled();
    return InstallStatus(
      installed: installed,
      version: installed ? installedVersion : null,
    );
  }

  @override
  Future<bool> open(GameVersion v) async {
    opened.add(v);
    return pendingOpen?.future ?? openResult;
  }
}

const _wuwa = 'Wuthering Waves Convene Gacha Analyzer';
const _genshin = 'Genshin Impact Wish Gacha Analyzer';
const _openKey = ValueKey('gameVersions.open.wuwa');

void main() {
  late _FakeApps apps;

  setUp(() => apps = _FakeApps());

  /// 以 [size]、[textScale] 掛上英文語系的 [GameVersionsPage]；給 [showPage] 時由它切換頁面是否顯示。
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    double textScale = 1,
    ValueNotifier<bool>? showPage,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sisterAppsProvider.overrideWithValue(apps),
          appVersionProvider.overrideWithValue('1.11.0'),
        ],
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: showPage == null
                ? const GameVersionsPage()
                : ValueListenableBuilder<bool>(
                    valueListenable: showPage,
                    builder: (_, show, _) =>
                        show ? const GameVersionsPage() : const SizedBox(),
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('current app is on top with in-use chip and no open button', (
    tester,
  ) async {
    await pump(tester);
    final genshinTop = tester.getTopLeft(find.text(_genshin)).dy;
    expect(genshinTop, lessThan(tester.getTopLeft(find.text(_wuwa)).dy));
    expect(find.text('In use'), findsOneWidget);
    expect(find.textContaining('v1.11.0'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('gameVersions.open.genshin')),
      findsNothing,
    );
  });

  testWidgets('installed sibling shows installed chip and open button', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Installed'), findsOneWidget);
    expect(find.byKey(_openKey), findsOneWidget);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(apps.opened.single.id, GameVersionId.wuwa);
  });

  testWidgets('installed sibling shows its version after the chip', (
    tester,
  ) async {
    apps.installedVersion = '1.9.0';
    await pump(tester);
    expect(find.text('Installed'), findsOneWidget);
    expect(find.text('v1.9.0'), findsOneWidget);
  });

  testWidgets('installed sibling without version shows only the chip', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Installed'), findsOneWidget);
    // 只有目前使用中那張卡片帶版本號。
    expect(find.textContaining(RegExp(r'^v\d')), findsOneWidget);
  });

  testWidgets('not installed sibling shows chip and no open button', (
    tester,
  ) async {
    apps.nextInstalled = () async => false;
    await pump(tester);
    expect(find.text('Not installed'), findsOneWidget);
    expect(find.byKey(_openKey), findsNothing);
  });

  testWidgets('no chip while detection is pending', (tester) async {
    final pending = Completer<bool>();
    apps.nextInstalled = () => pending.future;
    await pump(tester);
    expect(find.text('Installed'), findsNothing);
    expect(find.text('Not installed'), findsNothing);
    expect(find.byKey(_openKey), findsNothing);
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Installed'), findsOneWidget);
  });

  testWidgets('every card shows three links with the right urls', (
    tester,
  ) async {
    final launcher = installFakeUrlLauncher();
    await pump(tester);
    for (final v in kGameVersions) {
      for (final link in ['github', 'windows', 'play']) {
        await tester.tap(
          find.byKey(ValueKey('gameVersions.link.${v.id.name}.$link')),
        );
        await tester.pumpAndSettle();
      }
    }
    expect(launcher.launched, [
      for (final v in kGameVersions) ...[
        v.githubUri.toString(),
        v.windowsDownloadUri.toString(),
        v.playUri.toString(),
      ],
    ]);
  });

  testWidgets('open failure shows a snackbar and re-detects', (tester) async {
    apps.openResult = false;
    await pump(tester);
    final before = apps.checks;
    apps.nextInstalled = () async => false;
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(
      find.text("Couldn't open it. It may have been uninstalled."),
      findsOneWidget,
    );
    expect(apps.checks, before + 1);
    expect(find.text('Not installed'), findsOneWidget);
  });

  testWidgets('leaving the page while open is pending does not throw', (
    tester,
  ) async {
    await pump(tester);
    apps.pendingOpen = Completer<bool>();
    await tester.tap(find.byKey(_openKey));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    apps.pendingOpen!.complete(false);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving the page while detection is pending drops the result', (
    tester,
  ) async {
    final pending = Completer<bool>();
    apps.nextInstalled = () => pending.future;
    final showPage = ValueNotifier(true);
    addTearDown(showPage.dispose);
    await pump(tester, showPage: showPage);
    showPage.value = false;
    await tester.pump();
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    apps.nextInstalled = () async => false;
    showPage.value = true;
    await tester.pumpAndSettle();
    expect(apps.checks, 2);
    expect(find.text('Not installed'), findsOneWidget);
  });

  testWidgets('status chip dot is smaller than the state icons', (
    tester,
  ) async {
    await pump(tester);
    expect(tester.widget<Icon>(find.byIcon(Icons.circle)).size, 8);
    expect(tester.widget<Icon>(find.byIcon(Icons.check)).size, 14);
  });

  testWidgets('resume re-detects without flashing not installed', (
    tester,
  ) async {
    await pump(tester);
    final pending = Completer<bool>();
    apps.nextInstalled = () => pending.future;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('Installed'), findsOneWidget);
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Not installed'), findsOneWidget);
  });

  testWidgets('phone portrait puts open as a full-width 48dp bottom button', (
    tester,
  ) async {
    await pump(tester, size: const Size(390, 844));
    final button = tester.getRect(find.byKey(_openKey));
    final card = tester.getRect(
      find.byKey(const ValueKey('gameVersions.card.wuwa')),
    );
    expect(button.height, 48);
    expect(button.width, greaterThan(card.width * 0.8));
    final playLink = tester.getRect(
      find.byKey(const ValueKey('gameVersions.link.wuwa.play')),
    );
    expect(button.top, greaterThan(playLink.bottom));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop puts open at the header right', (tester) async {
    await pump(tester);
    final button = tester.getRect(find.byKey(_openKey));
    final name = tester.getRect(find.text(_wuwa));
    expect(button.top, lessThan(name.bottom));
    expect(button.left, greaterThan(name.right));
  });

  testWidgets('phone landscape puts open at the header right', (tester) async {
    await pump(tester, size: const Size(844, 390));
    final button = tester.getRect(find.byKey(_openKey));
    final name = tester.getRect(find.text(_wuwa));
    expect(button.top, lessThan(name.bottom));
    expect(button.left, greaterThan(name.right));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final size in const [Size(320, 640), Size(640, 360)]) {
    testWidgets(
      'no overflow at ${size.width.toInt()}x${size.height.toInt()} with 1.3x text',
      (tester) async {
        await pump(tester, size: size, textScale: 1.3);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
