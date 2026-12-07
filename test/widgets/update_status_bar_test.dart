import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/play_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/play_update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/update_status_bar.dart';

import '../helpers/fake_url_launcher.dart';

/// 可手動切換階段與 tag、記錄 install 呼叫的 Play 下載替身。
class _Play extends PlayUpdateDownloadNotifier {
  /// [tag] 回傳的值。
  String? fakeTag;

  /// install 被呼叫的次數。
  int installs = 0;

  /// 把階段設為 [phase]、tag 設為 [tag]。
  void set(UpdateDownloadPhase phase, [String? tag]) {
    fakeTag = tag;
    state = phase;
  }

  @override
  String? get tag => fakeTag;

  @override
  Future<void> install() async => installs++;
}

/// 可手動切換階段與 tag、記錄 install 呼叫的 Windows 下載替身。
class _Windows extends WindowsUpdateNotifier {
  /// [tag] 回傳的值。
  String? fakeTag;

  /// install 被呼叫的次數。
  int installs = 0;

  /// 把階段設為 [phase]、tag 設為 [tag]。
  void set(UpdateDownloadPhase phase, [String? tag]) {
    fakeTag = tag;
    state = phase;
  }

  @override
  String? get tag => fakeTag;

  @override
  Future<void> install() async => installs++;
}

void main() {
  late _Play play;
  late _Windows windows;
  late ProviderContainer container;

  /// 在 [width] 寬的頁面底部放 [UpdateStatusBar]；[android] 為 true 時模擬 Android。
  Future<AppLocalizations> pump(
    WidgetTester tester, {
    bool android = false,
    Locale locale = const Locale('zh'),
    double width = 360,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    play = _Play();
    windows = _Windows();
    container = ProviderContainer(
      overrides: [
        isAndroidProvider.overrideWithValue(android),
        playUpdateDownloadProvider.overrideWith(() => play),
        windowsUpdateProvider.overrideWith(() => windows),
        playDownloadProgressProvider.overrideWith(
          (ref) => const Stream.empty(),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: const Scaffold(
            body: Column(
              children: [
                Expanded(child: SizedBox.expand()),
                UpdateStatusBar(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(UpdateStatusBar)))!;
  }

  /// 狀態列目前的高度。
  double height(WidgetTester tester) =>
      tester.getSize(find.byType(UpdateStatusBar)).height;

  testWidgets('downloading shows the version and the progress', (tester) async {
    await pump(tester);
    container.read(windowsUpdateProgressProvider.notifier).set((
      bytes: 5 * 1024 * 1024,
      total: 11 * 1024 * 1024,
    ));
    windows.set(UpdateDownloadPhase.downloading, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(find.text('正在下載新版本 v1.11.0...'), findsOneWidget);
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('5.0 MB / 11.0 MB'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(height(tester), greaterThan(0));
  });

  testWidgets('windows: downloaded shows the version and Install and restart', (
    tester,
  ) async {
    final l = await pump(tester);
    windows.set(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(find.text('新版本 v1.11.0 已下載完成'), findsOneWidget);
    expect(find.text(l.updateRestartAction), findsNothing);
    await tester.tap(find.text(l.updateInstallRestartAction));
    expect(windows.installs, 1);
    expect(play.installs, 0);
  });

  testWidgets('android: downloaded shows the version and Restart', (
    tester,
  ) async {
    final l = await pump(tester, android: true);
    play.set(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(find.text('新版本 v1.11.0 已下載完成'), findsOneWidget);
    expect(find.text(l.updateInstallRestartAction), findsNothing);
    await tester.tap(find.text(l.updateRestartAction));
    expect(play.installs, 1);
    expect(windows.installs, 0);
  });

  testWidgets('an unknown tag falls back to the text without a version', (
    tester,
  ) async {
    final l = await pump(tester, android: true);
    play.set(UpdateDownloadPhase.downloading);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.updateDownloadingMessage), findsOneWidget);
    play.set(UpdateDownloadPhase.downloaded);
    await tester.pumpAndSettle();
    expect(find.text(l.updateDownloadedMessage), findsOneWidget);
  });

  testWidgets('idle takes no height', (tester) async {
    await pump(tester);
    expect(height(tester), 0);
    windows.set(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(height(tester), greaterThan(0));
    windows.set(UpdateDownloadPhase.idle);
    await tester.pumpAndSettle();
    expect(height(tester), 0);
    expect(find.byType(TextButton), findsNothing);
  });

  /// 狀態列上的關閉按鈕。
  Finder closeButton(WidgetTester tester) => find.byTooltip(
    MaterialLocalizations.of(
      tester.element(find.byType(UpdateStatusBar)),
    ).closeButtonTooltip,
  );

  for (final android in [true, false]) {
    /// 依平台取得失敗訊息、動作按鈕文字與要開的網址。
    (String, String, String) expected(AppLocalizations l) => android
        ? (
            l.updateInAppUnavailable,
            l.updateOpenPlayStore,
            'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha',
          )
        : (
            l.updateInAppUnavailableWindows,
            l.updateOpenGitHub,
            'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/latest',
          );

    /// 把目前平台的 notifier 設為 [phase]。
    void setPhase(UpdateDownloadPhase phase) =>
        android ? play.set(phase) : windows.set(phase);

    /// 目前平台 notifier 的狀態。
    UpdateDownloadPhase phaseNow() => container.read(
      android ? playUpdateDownloadProvider : windowsUpdateProvider,
    );

    testWidgets('failed stays until the action opens the store '
        '(android=$android)', (tester) async {
      final launcher = installFakeUrlLauncher();
      final l = await pump(tester, android: android);
      final (message, action, url) = expected(l);
      setPhase(UpdateDownloadPhase.failed);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 1));
      expect(find.text(message), findsOneWidget);
      expect(height(tester), greaterThan(0));
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(launcher.launched, [url]);
      expect(phaseNow(), UpdateDownloadPhase.idle);
      expect(height(tester), 0);
    });

    testWidgets('failed closes with the close button (android=$android)', (
      tester,
    ) async {
      final launcher = installFakeUrlLauncher();
      final l = await pump(tester, android: android);
      setPhase(UpdateDownloadPhase.failed);
      await tester.pumpAndSettle();
      await tester.tap(closeButton(tester));
      await tester.pumpAndSettle();
      expect(launcher.launched, isEmpty);
      expect(phaseNow(), UpdateDownloadPhase.idle);
      expect(height(tester), 0);
      expect(find.text(expected(l).$1), findsNothing);
      // 再次失敗時重新出現。
      setPhase(UpdateDownloadPhase.failed);
      await tester.pumpAndSettle();
      expect(find.text(expected(l).$1), findsOneWidget);
    });

    testWidgets(
      'failed close button is a 48dp target in the text colour '
      '(android=$android)',
      (tester) async {
        await pump(tester, android: android);
        setPhase(UpdateDownloadPhase.failed);
        await tester.pumpAndSettle();
        final button = find.ancestor(
          of: closeButton(tester),
          matching: find.byType(IconButton),
        );
        final size = tester.getSize(button);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        final scheme = Theme.of(
          tester.element(find.byType(UpdateStatusBar)),
        ).colorScheme;
        expect(
          tester.widget<IconButton>(button).color,
          scheme.onInverseSurface,
        );
        expect(find.byIcon(Icons.close), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(
        android ? TargetPlatform.android : TargetPlatform.windows,
      ),
    );
  }

  testWidgets('failed message is in the live region', (tester) async {
    final semantics = tester.ensureSemantics();
    final l = await pump(tester);
    windows.set(UpdateDownloadPhase.failed);
    await tester.pumpAndSettle();
    final node = tester.getSemantics(
      find.ancestor(
        of: find.text(l.updateInAppUnavailableWindows),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
    );
    expect(node.flagsCollection.isLiveRegion, isTrue);
    expect(node.label, contains(l.updateInAppUnavailableWindows));
    semantics.dispose();
  });

  testWidgets('failed close sits level with the message at the end', (
    tester,
  ) async {
    final l = await pump(tester, width: 800);
    windows.set(UpdateDownloadPhase.failed);
    await tester.pumpAndSettle();
    final message = tester.getRect(find.text(l.updateInAppUnavailableWindows));
    final action = tester.getRect(find.text(l.updateOpenGitHub));
    final close = tester.getRect(closeButton(tester));
    expect(close.left, greaterThan(action.right));
    expect((close.center.dy - message.center.dy).abs(), lessThan(2));
    expect((close.center.dy - action.center.dy).abs(), lessThan(2));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('wrapped failed keeps the close on the message row (de x1.3)', (
    tester,
  ) async {
    final l = await pump(
      tester,
      locale: const Locale('de'),
      width: 320,
      textScale: 1.3,
    );
    windows.set(UpdateDownloadPhase.failed);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final message = tester.getRect(find.text(l.updateInAppUnavailableWindows));
    final action = tester.getRect(find.text(l.updateOpenGitHub));
    final close = tester.getRect(closeButton(tester));
    final bar = tester.getRect(find.byType(UpdateStatusBar));
    expect(action.top, greaterThanOrEqualTo(message.bottom));
    expect(close.top, lessThanOrEqualTo(message.top));
    expect(close.bottom, lessThan(action.top + action.height / 2));
    expect(close.left, greaterThanOrEqualTo(message.right));
    expect(close.right, lessThanOrEqualTo(bar.right));
  });

  testWidgets('failed close is at the start side in RTL', (tester) async {
    final l = await pump(tester, locale: const Locale('ar'), width: 800);
    windows.set(UpdateDownloadPhase.failed);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final message = tester.getRect(find.text(l.updateInAppUnavailableWindows));
    final close = tester.getRect(closeButton(tester));
    expect(close.right, lessThanOrEqualTo(message.left));
  });

  testWidgets('uses the snackbar colours and announces changes', (
    tester,
  ) async {
    await pump(tester);
    windows.set(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    final scheme = Theme.of(
      tester.element(find.byType(UpdateStatusBar)),
    ).colorScheme;
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(UpdateStatusBar),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, scheme.inverseSurface);
    final text = tester.widget<RichText>(
      find.descendant(
        of: find.text('新版本 v1.11.0 已下載完成'),
        matching: find.byType(RichText),
      ),
    );
    expect(text.text.style?.color, scheme.onInverseSurface);
    expect(
      find.descendant(
        of: find.byType(UpdateStatusBar),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.liveRegion == true,
        ),
      ),
      findsOne,
    );
  });
}
