import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/gacha_types.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/team_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/banner_storage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/pages/app_shell.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/play_review.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/play_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/ads.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/app_release.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/cloud_sync.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/play_update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/review_prompt.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/settings.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/last_updated_label.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/team_links_bar.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/uid_indicator.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/update_status_bar.dart';

import '../helpers/fake_url_launcher.dart';

/// 已有一個帳號、記錄 update 呼叫次數的 repository 替身。
class _Repo extends GachaRepository {
  /// update 被呼叫的次數。
  int updates = 0;

  @override
  GachaState build() => GachaState(
    activeUid: '701000000',
    byUid: {
      '701000000': BannerStorage(
        uid: '701000000',
        lastUpdated: DateTime.now().toUtc(),
        banners: const {},
      ),
    },
    isBootstrapping: false,
  );

  @override
  Future<void> update({bool afterPairing = false}) async => updates++;

  /// 直接把更新進度設為 [p]。
  void setProgress(UpdateProgress p) => state = state.copyWith(progress: p);
}

/// 記錄 [onUpdateDialogClosed] 呼叫的評分替身。
class _Prompt extends ReviewPrompt {
  /// 建立替身。
  _Prompt() : super(gateway: _NoGateway(), isAndroid: false);

  /// 收到的完成狀態與「是否有其他對話框」。
  final calls = <(UpdateCompleted, bool)>[];

  @override
  Future<void> onUpdateDialogClosed(
    UpdateCompleted done, {
    required bool otherDialogOpen,
  }) async => calls.add((done, otherDialogOpen));
}

/// 不該被呼叫的 [ReviewGateway]。
class _NoGateway implements ReviewGateway {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('unexpected gateway call');
}

/// 不發請求的版本檢查替身。
class _Release extends AppReleaseNotifier {
  @override
  Future<void> check({required bool manual}) async {}

  /// 直接把狀態設為 [next]。
  void show(ReleaseCheckState next) => state = next;
}

/// 可手動切換階段、記錄 install 呼叫的下載替身。
class _Download extends PlayUpdateDownloadNotifier {
  /// install 被呼叫的次數。
  int installs = 0;

  /// [tag] 回傳的值。
  String? fakeTag;

  /// 直接把狀態設為 [phase]、tag 設為 [tag]。
  void setPhase(UpdateDownloadPhase phase, [String? tag]) {
    fakeTag = tag;
    state = phase;
  }

  @override
  String? get tag => fakeTag;

  @override
  Future<void> install() async => installs++;
}

/// 可手動切換階段、記錄 install 呼叫的 Windows 下載替身。
class _WindowsDownload extends WindowsUpdateNotifier {
  /// install 被呼叫的次數。
  int installs = 0;

  /// [tag] 回傳的值。
  String? fakeTag;

  /// 直接把狀態設為 [phase]、tag 設為 [tag]。
  void setPhase(UpdateDownloadPhase phase, [String? tag]) {
    fakeTag = tag;
    state = phase;
  }

  @override
  String? get tag => fakeTag;

  @override
  Future<void> install() async => installs++;
}

/// 不跑同意流程、廣告維持關閉的廣告替身。
class _Ads extends AdsController {
  @override
  Future<void> start() async {}
}

/// 不啟動同步的雲端同步替身。
class _Sync extends CloudSyncNotifier {
  @override
  Future<void> start() async {}
}

void main() {
  late _Repo repo;
  late ProviderContainer container;
  late _Download download;
  late _Release release;
  late _WindowsDownload windows;
  late StreamController<UpdateDownloadProgress> progress;
  late _Prompt prompt;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// 以 [size] 開啟外殼（起始於 [initialLocation]）；路由頁面只顯示 `page:<path>`；[android] 為 true 時模擬 Android。
  Future<AppLocalizations> pump(
    WidgetTester tester,
    Size size, {
    bool android = false,
    Locale locale = const Locale('zh'),
    double textScale = 1,
    String? alias,
    double keyboard = 0,
    String initialLocation = '/',
    Widget? body,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    repo = _Repo();
    download = _Download();
    windows = _WindowsDownload();
    progress = StreamController<UpdateDownloadProgress>.broadcast();
    addTearDown(progress.close);
    prompt = _Prompt();
    container = ProviderContainer(
      overrides: [
        appVersionProvider.overrideWithValue('1.8.1'),
        gachaRepositoryProvider.overrideWith(() => repo),
        appReleaseProvider.overrideWith(() => release = _Release()),
        cloudSyncProvider.overrideWith(_Sync.new),
        playUpdateDownloadProvider.overrideWith(() => download),
        windowsUpdateProvider.overrideWith(() => windows),
        playDownloadProgressProvider.overrideWith((ref) => progress.stream),
        reviewPromptProvider.overrideWithValue(prompt),
        if (android) ...[
          isAndroidProvider.overrideWithValue(true),
          adsProvider.overrideWith(_Ads.new),
        ],
      ],
    );
    addTearDown(container.dispose);
    // 替身要先建好才能直接改狀態；狀態列收起（例如開著鍵盤）時沒有人讀它們。
    container
      ..read(playUpdateDownloadProvider)
      ..read(windowsUpdateProvider);
    await container.read(settingsProvider.notifier).waitForLoad();
    if (alias != null) {
      await container
          .read(settingsProvider.notifier)
          .setUidAlias('701000000', alias);
    }
    Widget page(GoRouterState s) => body ?? Text('page:${s.uri.path}');
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        ShellRoute(
          builder: (_, _, child) => AppShell(child: child),
          routes: [
            GoRoute(path: '/', builder: (_, s) => page(s)),
            GoRoute(path: '/banner/:type', builder: (_, s) => page(s)),
            GoRoute(path: '/contributors', builder: (_, s) => page(s)),
            GoRoute(path: '/settings', builder: (_, s) => page(s)),
            GoRoute(path: '/games', builder: (_, s) => page(s)),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(AppShell)))!;
  }

  /// 抽屜按鈕（Scaffold 自動加在 AppBar 左上）。
  Finder drawerButton(WidgetTester tester) => find.byTooltip(
    MaterialLocalizations.of(
      tester.element(find.byType(AppShell)),
    ).openAppDrawerTooltip,
  );

  testWidgets('closing a completed update dialog notifies ReviewPrompt', (
    tester,
  ) async {
    await pump(tester, const Size(360, 800));
    final done = UpdateCompleted(
      totalNewRecords: 1,
      failedBanners: const [],
      updatedAt: DateTime.utc(2026, 12, 4),
      hoYoWikiImagesDownloaded: 0,
      fromRecordUpdate: true,
    );
    repo.setProgress(done);
    await tester.pumpAndSettle();
    expect(prompt.calls, isEmpty);
    repo.clearProgress();
    await tester.pumpAndSettle();
    expect(prompt.calls, hasLength(1));
    expect(prompt.calls.single.$1, same(done));
    expect(prompt.calls.single.$2, isFalse);
  });

  /// 底部的更新狀態列。
  Finder statusBar() => find.byType(UpdateStatusBar);

  testWidgets('android: downloaded shows a restart bar with the Play version', (
    tester,
  ) async {
    final l = await pump(tester, const Size(360, 800), android: true);
    expect(tester.getSize(statusBar()).height, 0);
    download.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    expect(find.text(l.updateDownloadedVersionMessage('v1.11.0')), findsOne);
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.text(l.updateRestartAction));
    expect(download.installs, 1);
    expect(windows.installs, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('android: downloading shows progress until it is downloaded', (
    tester,
  ) async {
    // Play 在背景下載；沒有提示時，從確認視窗回來後畫面像是什麼都沒發生。
    final l = await pump(tester, const Size(360, 800), android: true);
    download.setPhase(UpdateDownloadPhase.downloading, 'v1.11.0');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.updateDownloadingVersionMessage('v1.11.0')), findsOne);
    expect(find.byType(SnackBar), findsNothing);
    // 總大小未知時是不確定進度條、沒有百分比。
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );

    progress.add((bytes: 5 * 1024 * 1024, total: 11 * 1024 * 1024));
    await tester.pump();
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('5.0 MB / 11.0 MB'), findsOneWidget);
    await tester.pump(const Duration(minutes: 5));
    expect(find.text(l.updateDownloadingVersionMessage('v1.11.0')), findsOne);

    download.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(
      find.text(l.updateDownloadingVersionMessage('v1.11.0')),
      findsNothing,
    );
    expect(find.text(l.updateDownloadedVersionMessage('v1.11.0')), findsOne);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('android: a version code without a tag keeps the old text', (
    tester,
  ) async {
    final l = await pump(tester, const Size(360, 800), android: true);
    download.setPhase(UpdateDownloadPhase.downloaded);
    await tester.pumpAndSettle();
    expect(find.text(l.updateDownloadedMessage), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final locale in AppLocalizations.supportedLocales) {
    for (final scale in const [1.0, 1.3]) {
      testWidgets('in-app update failure offers Google Play; denial stays '
          'silent ($locale x$scale)', (tester) async {
        final launcher = installFakeUrlLauncher();
        final l = await pump(
          tester,
          const Size(320, 640),
          android: true,
          locale: locale,
          textScale: scale,
        );
        download.setPhase(UpdateDownloadPhase.downloading);
        await tester.pump();
        download.setPhase(UpdateDownloadPhase.idle);
        await tester.pumpAndSettle();
        expect(tester.getSize(statusBar()).height, 0);

        download.setPhase(UpdateDownloadPhase.failed);
        await tester.pumpAndSettle();
        // 失敗提示留在狀態列，不會像 SnackBar 幾秒就消失。
        await tester.pump(const Duration(seconds: 10));
        expect(find.text(l.updateInAppUnavailable), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text(l.updateOpenPlayStore));
        await tester.pumpAndSettle();
        expect(launcher.launched, [
          'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha',
        ]);
        expect(find.text(l.updateInAppUnavailable), findsNothing);
        expect(tester.getSize(statusBar()).height, 0);
      });
    }
  }

  testWidgets('windows: downloaded shows an Install and restart bar', (
    tester,
  ) async {
    final l = await pump(tester, const Size(1280, 800));
    windows.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pump();
    await tester.pump(const Duration(minutes: 5));
    expect(find.text(l.updateDownloadedVersionMessage('v1.11.0')), findsOne);
    expect(find.text(l.updateRestartAction), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await tester.tap(find.text(l.updateInstallRestartAction));
    expect(windows.installs, 1);
    expect(download.installs, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('windows: downloaded bar fits a phone-width window (de x1.3)', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const Size(320, 640),
      locale: const Locale('de'),
      textScale: 1.3,
    );
    windows.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(find.text(l.updateDownloadedVersionMessage('v1.11.0')), findsOne);
    expect(find.text(l.updateInstallRestartAction), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text(l.updateInstallRestartAction));
    expect(windows.installs, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('windows: downloading shows progress from the Windows notifier', (
    tester,
  ) async {
    final l = await pump(tester, const Size(1280, 800));
    windows.setPhase(UpdateDownloadPhase.downloading, 'v1.11.0');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(l.updateDownloadingVersionMessage('v1.11.0')), findsOne);
    container.read(windowsUpdateProgressProvider.notifier).set((
      bytes: 5 * 1024 * 1024,
      total: 11 * 1024 * 1024,
    ));
    // Play 的進度不該出現在 Windows。
    progress.add((bytes: 1, total: 11 * 1024 * 1024));
    await tester.pump();
    expect(find.text('45%'), findsOneWidget);
    expect(find.text('5.0 MB / 11.0 MB'), findsOneWidget);

    windows.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(
      find.text(l.updateDownloadingVersionMessage('v1.11.0')),
      findsNothing,
    );
    expect(find.text(l.updateDownloadedVersionMessage('v1.11.0')), findsOne);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final android in [true, false]) {
    testWidgets('status bar disappears when the phase leaves downloaded '
        '(android=$android)', (tester) async {
      await pump(tester, const Size(1280, 800), android: android);
      void setPhase(UpdateDownloadPhase p) => android
          ? download.setPhase(p, 'v1.11.0')
          : windows.setPhase(p, 'v1.11.0');
      setPhase(UpdateDownloadPhase.downloaded);
      await tester.pumpAndSettle();
      expect(tester.getSize(statusBar()).height, greaterThan(0));
      setPhase(UpdateDownloadPhase.idle);
      await tester.pumpAndSettle();
      expect(tester.getSize(statusBar()).height, 0);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  // 三種版面：狀態列在內容欄最底部、頁尾之上，佔版面高度而不是疊在內容上，也不蓋到側欄。
  for (final (layout, size, platform, android) in const [
    ('phone portrait', Size(360, 800), TargetPlatform.android, true),
    ('phone landscape', Size(800, 360), TargetPlatform.android, true),
    ('desktop', Size(1280, 800), TargetPlatform.windows, false),
  ]) {
    for (final (locale, scale) in const [
      (Locale('zh'), 1.0),
      (Locale('en'), 1.0),
      (Locale('de'), 1.3),
      (Locale('ja'), 1.3),
    ]) {
      for (final phase in const [
        UpdateDownloadPhase.downloading,
        UpdateDownloadPhase.downloaded,
        UpdateDownloadPhase.failed,
      ]) {
        testWidgets('$layout: ${phase.name} bar sits below the page without '
            'overlap ($locale x$scale)', (tester) async {
          await pump(
            tester,
            size,
            android: android,
            locale: locale,
            textScale: scale,
            body: const SizedBox.expand(key: Key('page')),
          );
          // 測試字型下，展開側欄底部按鈕在桌面 de x1.3 有與狀態列無關的既有溢出；只檢查狀態列出現後的版面。
          if (platform == TargetPlatform.windows &&
              locale == const Locale('de')) {
            tester.takeException();
          }
          final page = find.byKey(const Key('page'));
          final idlePage = tester.getRect(page);
          android
              ? download.setPhase(phase, 'v1.11.0')
              : windows.setPhase(phase, 'v1.11.0');
          await tester.pump();
          // 確定的進度，不確定進度條會讓 pumpAndSettle 等不完；Play 的進度要等狀態列訂閱後才送。
          container.read(windowsUpdateProgressProvider.notifier).set((
            bytes: 5 * 1024 * 1024,
            total: 11 * 1024 * 1024,
          ));
          progress.add((bytes: 5 * 1024 * 1024, total: 11 * 1024 * 1024));
          await tester.pumpAndSettle();
          final e = tester.takeException();
          expect(
            e,
            isNull,
            reason: e is FlutterError ? e.toStringDeep() : '$e',
          );
          final bar = tester.getRect(statusBar());
          final shown = tester.getRect(page);
          expect(bar.height, greaterThan(0));
          expect(shown.height, lessThan(idlePage.height));
          expect(shown.bottom, lessThanOrEqualTo(bar.top + 0.5));
          expect(bar.left, closeTo(shown.left, 0.5));
          expect(bar.width, closeTo(shown.width, 0.5));
          final footer = find.byKey(const Key('shell-bottom-bar'));
          if (footer.evaluate().isEmpty) {
            expect(bar.bottom, lessThanOrEqualTo(size.height + 0.5));
          } else {
            expect(bar.bottom, closeTo(tester.getRect(footer).top, 0.5));
          }
        }, variant: TargetPlatformVariant.only(platform));
      }
    }
  }

  testWidgets('phone landscape: bar content stays above the gesture bar', (
    tester,
  ) async {
    // 橫向沒有頁尾，狀態列自己避開手勢列；背景仍延伸到螢幕底。
    final l = await pump(tester, const Size(800, 360), android: true);
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    download.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text(l.updateRestartAction)).bottom,
      lessThanOrEqualTo(360 - 24),
    );
    expect(tester.getRect(statusBar()).bottom, 360);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone portrait: footer already covers the gesture bar', (
    tester,
  ) async {
    // 有頁尾時由頁尾避開手勢列，狀態列不再多墊一次。
    await pump(tester, const Size(360, 800), android: true);
    download.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    final plain = tester.getSize(statusBar()).height;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(tester.getSize(statusBar()).height, plain);
    expect(
      tester.getRect(statusBar()).bottom,
      tester.getRect(find.byKey(const Key('shell-bottom-bar'))).top,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone landscape keyboard hides the status bar until it closes', (
    tester,
  ) async {
    // 橫向開鍵盤後只剩約 110dp，跟頁尾一樣先收起，把高度留給輸入框。
    await pump(tester, const Size(800, 360), android: true, keyboard: 250);
    download.setPhase(UpdateDownloadPhase.downloaded, 'v1.11.0');
    await tester.pumpAndSettle();
    final e = tester.takeException();
    expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
    expect(statusBar(), findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.getSize(statusBar()).height, greaterThan(0));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('windows: every Update press on a release without digest shows '
      'the failure bar again', (tester) async {
    final l = await pump(tester, const Size(1280, 800));
    final noDigest = AppRelease(
      tagName: 'v1.9.0',
      version: '1.9.0',
      name: 'v1.9.0',
      body: '',
      htmlUrl: 'https://example.com/v1.9.0',
      publishedAt: DateTime.utc(2026, 12),
    );
    for (var i = 0; i < 2; i++) {
      release.show(const ReleaseIdle());
      release.show(ReleaseAvailable([noDigest], inAppInstall: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l.updateButtonUpdate));
      await tester.pumpAndSettle();
      expect(
        find.text(l.updateInAppUnavailableWindows),
        findsOneWidget,
        reason: 'press ${i + 1}',
      );
      // 失敗提示一直留著，關掉後再按第二次。
      await tester.pump(const Duration(seconds: 10));
      expect(find.text(l.updateInAppUnavailableWindows), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(
        find.byTooltip(
          MaterialLocalizations.of(
            tester.element(statusBar()),
          ).closeButtonTooltip,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l.updateInAppUnavailableWindows), findsNothing);
      expect(tester.getSize(statusBar()).height, 0);
    }
  });

  for (final (locale, scale) in [
    for (final locale in AppLocalizations.supportedLocales)
      for (final scale in const [1.0, 1.3]) (locale, scale),
  ]) {
    testWidgets('windows: failure offers GitHub without overflow '
        '($locale x$scale)', (tester) async {
      final launcher = installFakeUrlLauncher();
      final l = await pump(
        tester,
        const Size(320, 640),
        locale: locale,
        textScale: scale,
      );
      windows.setPhase(UpdateDownloadPhase.failed);
      await tester.pumpAndSettle();
      expect(find.text(l.updateInAppUnavailableWindows), findsOneWidget);
      expect(find.text(l.updateInAppUnavailable), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text(l.updateOpenGitHub));
      await tester.pumpAndSettle();
      expect(launcher.launched, [
        'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/latest',
      ]);
      expect(find.text(l.updateInAppUnavailableWindows), findsNothing);
      expect(tester.getSize(statusBar()).height, 0);
    });
  }

  testWidgets('phone portrait uses a drawer instead of the rail', (
    tester,
  ) async {
    final l = await pump(tester, const Size(360, 800));
    expect(drawerButton(tester), findsOneWidget);
    expect(find.text(l.navOverview), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('drawer lists the same destinations as the rail', (tester) async {
    final l = await pump(tester, const Size(360, 800));
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    // 頌願「常駐」與祈願「常駐」同名，頌願區段改用「活動」代表。
    for (final label in [
      l.navOverview,
      l.navCharacter,
      l.navOdesEvent,
      l.navContributors,
      l.navSettings,
    ]) {
      final f = find.text(label);
      await tester.scrollUntilVisible(
        f,
        50,
        scrollable: find
            .descendant(
              of: find.byType(Drawer),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(f, findsOneWidget, reason: label);
      expect(
        tester
            .getSize(find.ancestor(of: f, matching: find.byType(InkWell)).first)
            .height,
        greaterThanOrEqualTo(48),
        reason: label,
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('tapping a drawer item navigates and closes the drawer', (
    tester,
  ) async {
    final l = await pump(tester, const Size(360, 800));
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.navWeapon));
    await tester.pumpAndSettle();
    expect(
      find.text('page:/banner/${gachaTypes[1].gachaType}'),
      findsOneWidget,
    );
    expect(find.byType(Drawer), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('drawer marks the current odes page', (tester) async {
    final firstOdes = gachaTypes.firstWhere(
      (t) => t.category == GachaCategory.odes,
    );
    final firstGacha = gachaTypes.firstWhere(
      (t) => t.category == GachaCategory.gacha,
    );
    final l = await pump(
      tester,
      const Size(360, 800),
      initialLocation: '/banner/${firstOdes.gachaType}',
    );
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    // 選中項目換成實心圖示：第一個頌願選中，第一個祈願（角色）沒有。
    expect(
      find.descendant(of: drawer, matching: find.byIcon(Icons.auto_awesome)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: drawer, matching: find.byIcon(Icons.person)),
      findsNothing,
    );
    await tester.tap(find.text(l.navCharacter));
    await tester.pumpAndSettle();
    expect(find.text('page:/banner/${firstGacha.gachaType}'), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone landscape also uses the drawer', (tester) async {
    await pump(tester, const Size(800, 360));
    expect(drawerButton(tester), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop keeps the rail and the version', (tester) async {
    final l = await pump(tester, const Size(1280, 800));
    expect(drawerButton(tester), findsNothing);
    expect(find.text(l.navOverview), findsOneWidget);
    expect(find.textContaining('v1.8.1'), findsOneWidget);
    expect(find.text(TeamInfo.name), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  // 測試字型把拉丁字母與數字畫成全形寬，帳號標示會比實際寬很多；有別名的情況改在 800 寬檢查。
  for (final (name, size, locale, alias) in [
    ('640 zh', const Size(640, 450), const Locale('zh'), null),
    ('640 en', const Size(640, 450), const Locale('en'), null),
    ('800 zh alias', const Size(800, 450), const Locale('zh'), '主帳號別名'),
  ]) {
    testWidgets('narrow desktop title ellipsizes instead of clipping ($name)', (
      tester,
    ) async {
      await pump(tester, size, locale: locale, alias: alias);
      expect(tester.takeException(), isNull);
      final title = tester.widget<Text>(find.textContaining('v1.8.1'));
      expect(title.overflow, TextOverflow.ellipsis);
      expect(title.maxLines, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }

  for (final (name, locale, scale) in [
    ('zh', const Locale('zh'), 1.0),
    ('en', const Locale('en'), 1.0),
    ('large text', const Locale('zh'), 1.3),
  ]) {
    testWidgets('phone title hides the version and never overflows ($name)', (
      tester,
    ) async {
      await pump(
        tester,
        const Size(360, 800),
        locale: locale,
        textScale: scale,
        alias: 'AVeryLongAccountAliasName',
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('v1.8.1'), findsNothing);
      expect(find.textContaining('701000000'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('phone update button is an icon with a tooltip', (tester) async {
    final l = await pump(tester, const Size(360, 800));
    final button = find.byTooltip(l.actionUpdate);
    expect(
      find.ancestor(of: button, matching: find.byType(IconButton)),
      findsOneWidget,
    );
    await tester.tap(button);
    await tester.pump();
    expect(repo.updates, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (name, locale) in [('ja', Locale('ja')), ('en', Locale('en'))]) {
    testWidgets('account menu fits a phone and shows the full alias ($name)', (
      tester,
    ) async {
      await pump(
        tester,
        const Size(360, 800),
        locale: locale,
        textScale: 1.3,
        alias: 'MainAcct',
      );
      await tester.tap(find.byType(AccountTriggerButton));
      await tester.pumpAndSettle();
      final e = tester.takeException();
      expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
      final menuAlias = tester.renderObject<RenderParagraph>(
        find.text('MainAcct').last,
      );
      expect(menuAlias.didExceedMaxLines, isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('phone account button uses 12dp side padding', (tester) async {
    // 按鈕內距從 24 縮到 12，360dp 手機上 UID 才放得下。
    await pump(tester, const Size(360, 800));
    final button = tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byType(AccountTriggerButton),
        matching: find.byType(OutlinedButton),
      ),
    );
    final padding = button.style!.padding!.resolve({});
    expect(padding, const EdgeInsets.symmetric(horizontal: 12));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone landscape with the keyboard open hides the footer', (
    tester,
  ) async {
    // 橫向手機開鍵盤後只剩約 50dp，固定的底部狀態列會把畫面擠到溢出。
    await pump(tester, const Size(800, 360), keyboard: 250);
    final e = tester.takeException();
    expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
    expect(find.byType(TeamLinksBar), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone portrait with the keyboard open hides the footer', (
    tester,
  ) async {
    // 直向才有底部列；開著鍵盤時一樣收起，把高度留給輸入框。
    await pump(tester, const Size(360, 800), keyboard: 300);
    final e = tester.takeException();
    expect(e, isNull, reason: e is FlutterError ? e.toStringDeep() : '$e');
    expect(find.byKey(const Key('shell-bottom-bar')), findsNothing);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shell-bottom-bar')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone footer is 48dp tall', (tester) async {
    await pump(tester, const Size(360, 800));
    expect(
      tester.getSize(find.byKey(const Key('shell-bottom-bar'))).height,
      48,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone bottom bar has no team links in portrait or landscape', (
    tester,
  ) async {
    await pump(tester, const Size(360, 800));
    final bar = find.byKey(const Key('shell-bottom-bar'));
    expect(
      find.descendant(of: bar, matching: find.byType(LastUpdatedLabel)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bar, matching: find.byType(TeamLinksBar)),
      findsNothing,
    );
    await pump(tester, const Size(800, 360));
    expect(find.byKey(const Key('shell-bottom-bar')), findsNothing);
    expect(find.byType(LastUpdatedLabel), findsNothing);
    expect(find.byType(TeamLinksBar), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone landscape has no footer', (tester) async {
    await pump(tester, const Size(800, 360));
    expect(find.byKey(const Key('shell-bottom-bar')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('desktop bottom bar keeps the one-row team links', (
    tester,
  ) async {
    await pump(tester, const Size(1280, 800));
    final bar = find.byKey(const Key('shell-bottom-bar'));
    expect(
      find.descendant(of: bar, matching: find.byType(LastUpdatedLabel)),
      findsOneWidget,
    );
    final links = find.descendant(of: bar, matching: find.byType(TeamLinksBar));
    expect(links, findsOneWidget);
    expect(tester.widget<TeamLinksBar>(links).stacked, isFalse);
    expect(find.byType(Drawer), findsNothing);
    final icon = tester.getRect(find.byType(FaIcon).first);
    final name = tester.getRect(find.text(TeamInfo.name));
    expect((icon.center.dy - name.center.dy).abs(), lessThan(8));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  for (final (name, size) in const [
    ('portrait', Size(360, 800)),
    ('landscape', Size(914, 411)),
  ]) {
    testWidgets('phone drawer shows the stacked team links ($name)', (
      tester,
    ) async {
      await pump(tester, size);
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      final bar = find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(TeamLinksBar),
      );
      expect(bar, findsOneWidget);
      expect(tester.widget<TeamLinksBar>(bar).stacked, isTrue);
      expect(find.text(TeamInfo.name), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  for (final (name, size) in const [
    ('portrait', Size(360, 800)),
    ('landscape', Size(914, 411)),
  ]) {
    testWidgets('drawer team links stack icons over the team name ($name)', (
      tester,
    ) async {
      await pump(tester, size);
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      final bar = find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(TeamLinksBar),
      );
      await tester.ensureVisible(bar);
      await tester.pumpAndSettle();
      final buttons = find.descendant(
        of: bar,
        matching: find.byType(IconButton),
      );
      expect(buttons, findsNWidgets(4));
      var iconsBottom = 0.0;
      var iconsLeft = double.infinity;
      var iconsRight = 0.0;
      for (var i = 0; i < 4; i++) {
        final rect = tester.getRect(buttons.at(i));
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));
        iconsBottom = rect.bottom > iconsBottom ? rect.bottom : iconsBottom;
        iconsLeft = rect.left < iconsLeft ? rect.left : iconsLeft;
        iconsRight = rect.right > iconsRight ? rect.right : iconsRight;
      }
      final nameRect = tester.getRect(find.text(TeamInfo.name));
      expect(iconsBottom, lessThanOrEqualTo(nameRect.top));
      // 兩行各自在抽屜可見內容間置中：圖示按鈕左右的空白對稱，名稱本身置中。
      final center = tester.getCenter(find.byType(Drawer)).dx;
      expect((iconsLeft + iconsRight) / 2, closeTo(center, 1));
      expect(nameRect.center.dx, closeTo(center, 1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  for (final locale in const [Locale('en'), Locale('ja')]) {
    testWidgets(
      'drawer team links fit at 1.3x text in ${locale.languageCode}',
      (tester) async {
        await pump(
          tester,
          const Size(360, 800),
          locale: locale,
          textScale: 1.3,
        );
        await tester.tap(drawerButton(tester));
        await tester.pumpAndSettle();
        final bar = find.descendant(
          of: find.byType(Drawer),
          matching: find.byType(TeamLinksBar),
        );
        await tester.ensureVisible(bar);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.ancestor(of: bar, matching: find.byType(FittedBox)),
          findsNothing,
        );
        final drawer = tester.getRect(find.byType(Drawer));
        final nameRect = tester.getRect(find.text(TeamInfo.name));
        expect(nameRect.left, greaterThanOrEqualTo(drawer.left));
        expect(nameRect.right, lessThanOrEqualTo(drawer.right));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('narrow phone footer swaps the last updated prefix for an icon', (
    tester,
  ) async {
    // 放大字級時前綴會把時間擠掉；手機狀態列不再放連結圖示，改用大字級重現。
    final l = await pump(
      tester,
      const Size(360, 800),
      locale: const Locale('en'),
      textScale: 2,
    );
    final full = l.footerLastUpdated(l.relativeNow);
    expect(find.byIcon(Icons.update), findsOneWidget);
    expect(find.text(l.relativeNow), findsOneWidget);
    expect(find.textContaining('Last updated'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.update));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(full), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (name, size, locale) in [
    ('zh phone', const Size(360, 800), const Locale('zh')),
    ('en desktop', const Size(1280, 800), const Locale('en')),
  ]) {
    testWidgets(
      'footer keeps the full last updated text when it fits ($name)',
      (tester) async {
        final l = await pump(tester, size, locale: locale);
        expect(find.byIcon(Icons.update), findsNothing);
        final prefix = l.footerLastUpdated('').trim();
        expect(find.textContaining(prefix, findRichText: true), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('system back closes the open drawer instead of leaving the app', (
    tester,
  ) async {
    // Android 16 的預測返回：App 沒先宣告「自己處理返回」時，系統會直接關掉 App。
    final handlesBack = <bool>[];
    var systemPops = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          handlesBack.add(call.arguments as bool);
        }
        if (call.method == 'SystemNavigator.pop') systemPops++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pump(tester, const Size(360, 800));
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    expect(handlesBack, isNotEmpty);
    expect(handlesBack.last, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
    expect(systemPops, 0);
    expect(find.byType(AppShell), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (name, size) in [
    ('phone', const Size(360, 800)),
    ('tablet', const Size(1280, 800)),
  ]) {
    testWidgets('system back on another page returns to the overview ($name)', (
      tester,
    ) async {
      var systemPops = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.pop') systemPops++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(tester, size);
      final router = GoRouter.of(tester.element(find.byType(AppShell)));
      for (final path in [
        '/banner/${gachaTypes.first.gachaType}',
        '/settings',
        '/contributors',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(find.text('page:$path'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('page:/'), findsOneWidget, reason: path);
        expect(systemPops, 0, reason: path);
      }

      // 在綜合頁才交給系統離開 App。
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(systemPops, 1);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('rotating with the drawer open does not throw', (tester) async {
    await pump(tester, const Size(360, 800));
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('crossing the breakpoint twice does not reopen the drawer', (
    tester,
  ) async {
    await pump(tester, const Size(500, 800));
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(500, 800);
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('phone app bar leaves the app name to the drawer header', (
    tester,
  ) async {
    final l = await pump(tester, const Size(360, 800));
    final appBar = find.byType(AppBar);
    expect(
      find.descendant(of: appBar, matching: find.text(l.appName)),
      findsNothing,
    );
    expect(
      find.descendant(of: appBar, matching: find.byType(Image)),
      findsNothing,
    );
    await tester.tap(drawerButton(tester));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    expect(
      find.descendant(of: drawer, matching: find.text(l.appName)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: drawer, matching: find.textContaining('v1.8.1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: drawer, matching: find.byType(Image)),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone account button gets the space the title used', (
    tester,
  ) async {
    // 舊版保留給 App 圖示的 48dp 讓給帳號按鈕；360 寬時上限從 160 變成 232。
    await pump(
      tester,
      const Size(360, 800),
      alias: 'AVeryLongAccountAliasName',
    );
    final indicator = tester.getRect(find.byType(UidIndicator));
    expect(indicator.width, greaterThan(160));
    expect(
      indicator.left,
      greaterThanOrEqualTo(tester.getRect(drawerButton(tester)).right),
    );
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final (name, size, pinned) in [
    ('portrait pins them', const Size(360, 800), true),
    ('landscape scrolls them with the list', const Size(800, 360), false),
  ]) {
    testWidgets('drawer contributors and settings: $name', (tester) async {
      // 橫向高度只剩約 360dp，固定在底部會占掉三分之一，改成跟著清單一起捲。
      final l = await pump(tester, size);
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      final list = find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .first;
      for (final label in [l.navContributors, l.navSettings, l.appName]) {
        final inList = find
            .descendant(of: list, matching: find.text(label))
            .evaluate()
            .isNotEmpty;
        // 頂部的 App 資訊一律跟著清單捲；貢獻者／設定只有高度夠時才固定。
        expect(inList, label == l.appName || !pinned, reason: label);
      }
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('phone landscape keeps the page clear of the camera cutout', (
    tester,
  ) async {
    // 橫向時開孔鏡頭在左邊；標題列由 AppBar 自己避開，內容區也要避開。
    await pump(tester, const Size(800, 360));
    tester.view.padding = const FakeViewPadding(left: 44);
    tester.view.viewPadding = const FakeViewPadding(left: 44);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('page:/')).left, greaterThanOrEqualTo(44));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('phone footer sits above the gesture bar', (tester) async {
    // 背景延伸到螢幕底，但文字要在手勢列上方。
    await pump(tester, const Size(360, 800));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(LastUpdatedLabel)).bottom,
      lessThanOrEqualTo(800 - 24),
    );
    expect(
      tester.getRect(find.byKey(const Key('shell-bottom-bar'))).bottom,
      800,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  group('phone landscape top bar collapse', () {
    /// 頂端標題列目前的高度。
    double barHeight(WidgetTester tester) =>
        tester.getSize(find.byKey(const Key('shell-top-bar'))).height;

    /// 一頁很長的垂直列表。
    final longList = ListView.builder(
      itemCount: 100,
      itemBuilder: (_, i) => SizedBox(height: 48, child: Text('row $i')),
    );

    /// 在列表上拖曳 [dy]（負值＝內容往上捲）並等動畫結束。
    Future<void> drag(WidgetTester tester, double dy) async {
      await tester.drag(find.byType(ListView), Offset(0, dy));
      await tester.pumpAndSettle();
    }

    testWidgets('collapses on scroll down and returns on scroll up', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      expect(barHeight(tester), kToolbarHeight);
      await drag(tester, -300);
      expect(barHeight(tester), lessThan(1));
      await drag(tester, 50);
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    /// 手指先往 [dy] 方向分 10 步拖動，放開前再往回退 2.5dp（實機每次滑動放開時都會這樣）。
    Future<void> swipeWithLiftBackStep(WidgetTester tester, double dy) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(Offset(0, dy / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.moveBy(Offset(0, -2.5 * dy.sign));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('a back-step at finger lift keeps it collapsed', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      await swipeWithLiftBackStep(tester, -200);
      expect(barHeight(tester), lessThan(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a back-step at finger lift keeps it shown', (tester) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -600);
      await drag(tester, 100);
      expect(barHeight(tester), kToolbarHeight);
      await swipeWithLiftBackStep(tester, 200);
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    /// 在列表上按住手指，先往上拖 60dp（越過捲動的觸控容差並收起標題列），再依序移動 [moves]，最後放開。
    ///
    /// 每一步之後記下標題列高度並回傳；放開後不再等慣性，避免慣性捲動影響結果。
    Future<List<double>> dragThen(
      WidgetTester tester,
      List<double> moves,
    ) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      for (var i = 0; i < 2; i++) {
        await gesture.moveBy(const Offset(0, -30));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(barHeight(tester), lessThan(1), reason: 'collapsed first');
      final heights = <double>[];
      for (final dy in moves) {
        await gesture.moveBy(Offset(0, dy));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 300));
        heights.add(barHeight(tester));
      }
      await gesture.up();
      return heights;
    }

    testWidgets('slow upward drag under 18dp keeps it collapsed', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      final heights = await dragThen(tester, [5, 5, 5, 5]);
      // 累計 15dp 仍未過觸控容差；第四步累計 20dp 才展開。
      expect(heights.take(3), everyElement(lessThan(1)));
      expect(heights.last, kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('changing direction mid-drag restarts the travel', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      // 往回 10、往前 5、再往回 10：換方向就從頭算，往回只累計到 10dp，不會展開。
      final heights = await dragThen(tester, [10, -5, 10]);
      expect(heights, everyElement(lessThan(1)));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('is always visible at the top of the page', (tester) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      await drag(tester, 1000);
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('ignores horizontal scrollers', (tester) async {
      await pump(
        tester,
        const Size(800, 360),
        body: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (var i = 0; i < 50; i++)
              SizedBox(width: 100, child: Text('c$i')),
          ],
        ),
      );
      await tester.drag(find.byType(ListView), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('rotating to portrait shows the collapsed bar at once', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      tester.view.physicalSize = const Size(360, 800);
      await tester.pump();
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('keyboard in landscape does not throw and bar returns', (
      tester,
    ) async {
      await pump(tester, const Size(800, 360), body: longList);
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(barHeight(tester), 0);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('navigating while collapsed shows the bar', (tester) async {
      await pump(tester, const Size(800, 360), body: longList);
      await drag(tester, -300);
      GoRouter.of(tester.element(find.byType(AppShell))).go('/settings');
      await tester.pumpAndSettle();
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('shows the bar when the page no longer needs scrolling', (
      tester,
    ) async {
      final count = ValueNotifier(100);
      addTearDown(count.dispose);
      await pump(
        tester,
        const Size(800, 360),
        body: ValueListenableBuilder(
          valueListenable: count,
          builder: (_, n, _) => ListView.builder(
            itemCount: n,
            itemBuilder: (_, i) => SizedBox(height: 48, child: Text('row $i')),
          ),
        ),
      );
      await drag(tester, -300);
      expect(barHeight(tester), lessThan(1));
      count.value = 2;
      await tester.pumpAndSettle();
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('collapse animates instead of jumping', (tester) async {
      await pump(tester, const Size(800, 360), body: longList);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(barHeight(tester), inExclusiveRange(0, kToolbarHeight));
      await tester.pumpAndSettle();
      expect(barHeight(tester), lessThan(1));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('portrait never collapses', (tester) async {
      await pump(tester, const Size(360, 800), body: longList);
      await drag(tester, -300);
      expect(barHeight(tester), kToolbarHeight);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('hidden bar leaves the semantics and focus trees', (
      tester,
    ) async {
      // ClipRect 只裁掉繪製；收起後讀屏和鍵盤焦點不能再停在看不到的按鈕上。
      final handle = tester.ensureSemantics();
      final l = await pump(tester, const Size(800, 360), body: longList);
      final menuLabel = MaterialLocalizations.of(
        tester.element(find.byType(AppShell)),
      ).openAppDrawerTooltip;

      /// 提示文字為 [tip] 的語意節點（圖示按鈕的名稱放在 tooltip 而非 label）。
      SemanticsFinder byTip(String tip) =>
          find.semantics.byPredicate((n) => n.tooltip == tip);

      /// 更新按鈕能不能取得焦點。
      bool refreshFocusable() =>
          Focus.of(tester.element(find.byIcon(Icons.refresh))).canRequestFocus;

      expect(byTip(l.actionUpdate), findsOne);
      expect(byTip(menuLabel), findsOne);
      expect(refreshFocusable(), isTrue);

      await drag(tester, -300);
      expect(barHeight(tester), lessThan(1));
      expect(byTip(l.actionUpdate), findsNothing);
      expect(byTip(menuLabel), findsNothing);
      expect(refreshFocusable(), isFalse);

      await drag(tester, 50);
      expect(barHeight(tester), kToolbarHeight);
      expect(byTip(l.actionUpdate), findsOne);
      expect(byTip(menuLabel), findsOne);
      expect(refreshFocusable(), isTrue);
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('stays put when collapsing would make the page fit', (
      tester,
    ) async {
      // 內容只比畫面多出不到一個標題列高：收起後就不用捲，又會被展開，每次拖動閃一下。
      await pump(
        tester,
        const Size(800, 360),
        body: ListView.builder(
          itemCount: 10,
          itemBuilder: (_, i) => SizedBox(height: 34, child: Text('row $i')),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      final heights = <double>[];
      for (var i = 0; i < 10; i++) {
        await gesture.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 16));
        heights.add(barHeight(tester));
      }
      await gesture.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        heights.add(barHeight(tester));
      }
      expect(heights, everyElement(kToolbarHeight));
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('collapse animation rebuilds only the bar height', (
      tester,
    ) async {
      // 收合動畫每幀只該改標題列高度；抽屜、側欄、按鈕不必跟著每幀重建。
      final l = await pump(tester, const Size(800, 360), body: longList);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      debugOnRebuildDirtyWidget = (element, _) {
        final w = element.widget;
        if (w is IconButton && w.tooltip == l.actionUpdate) builds++;
      };
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      debugOnRebuildDirtyWidget = previous;
      expect(barHeight(tester), lessThan(1));
      expect(builds, 0);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    /// 在列表上分 20 步慢慢往上拖 400dp，回傳期間 [AppShell] 重建的次數。
    Future<int> shellBuildsDuringSlowDrag(WidgetTester tester) async {
      var builds = 0;
      final previous = debugOnRebuildDirtyWidget;
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is AppShell) builds++;
      };
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ListView)),
      );
      for (var i = 0; i < 20; i++) {
        await gesture.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      debugOnRebuildDirtyWidget = previous;
      return builds;
    }

    for (final (name, size, platform) in [
      ('phone portrait', const Size(360, 800), TargetPlatform.android),
      ('desktop', const Size(1280, 800), TargetPlatform.windows),
    ]) {
      testWidgets('$name drag does not rebuild the shell', (tester) async {
        // 只有手機橫向會收起標題列；其他情況捲動不該讓外殼每幀重建。
        await pump(tester, size, body: longList);
        expect(await shellBuildsDuringSlowDrag(tester), 0);
      }, variant: TargetPlatformVariant.only(platform));
    }
  });

  group('game versions entry', () {
    const entry = ValueKey('shell.gameVersionsEntry');
    const drawerEntry = ValueKey('shell.drawerGameVersionsEntry');

    /// 側欄「綜合」文字是否以選取色顯示。
    bool overviewSelected(WidgetTester tester, AppLocalizations l) {
      final text = tester.widget<Text>(find.text(l.navOverview));
      final primary = Theme.of(
        tester.element(find.byType(AppShell)),
      ).colorScheme.primary;
      return text.style?.color == primary;
    }

    testWidgets('desktop: tapping the app name opens /games', (tester) async {
      final l = await pump(tester, const Size(1280, 800));
      expect(overviewSelected(tester, l), isTrue);
      await tester.tap(find.byKey(entry));
      await tester.pumpAndSettle();
      expect(find.text('page:/games'), findsOneWidget);
      expect(overviewSelected(tester, l), isFalse);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('desktop: entry has a tooltip and button semantics', (
      tester,
    ) async {
      final l = await pump(tester, const Size(1280, 800));
      expect(
        find.ancestor(
          of: find.byKey(entry),
          matching: find.byWidgetPredicate(
            (w) => w is Tooltip && w.message == l.gameVersionsTitle,
          ),
        ),
        findsOneWidget,
      );
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.byKey(entry)),
        isSemantics(
          label: '${l.appName} v1.8.1\n${l.gameVersionsTitle}',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('phone: drawer header closes the drawer and opens /games', (
      tester,
    ) async {
      await pump(tester, const Size(360, 800));
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      final handle = tester.ensureSemantics();
      final l = AppLocalizations.of(tester.element(find.byType(AppShell)))!;
      expect(
        tester.getSemantics(find.byKey(drawerEntry)),
        isSemantics(
          label: '${l.appName} v1.8.1\n${l.gameVersionsTitle}',
          isButton: true,
          hasTapAction: true,
        ),
      );
      handle.dispose();
      await tester.tap(find.byKey(drawerEntry));
      await tester.pumpAndSettle();
      expect(find.text('page:/games'), findsOneWidget);
      expect(find.byType(Drawer), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('phone: drawer header is framed only on /games', (
      tester,
    ) async {
      await pump(tester, const Size(360, 800));
      final accent = Theme.of(
        tester.element(find.byType(AppShell)),
      ).gacha.accentPrimary;
      final framed = find.descendant(
        of: find.byKey(drawerEntry),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              ((w.decoration! as BoxDecoration).border as Border?)?.top.color ==
                  accent,
        ),
      );
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      expect(framed, findsNothing);
      await tester.tap(find.byKey(drawerEntry));
      await tester.pumpAndSettle();
      await tester.tap(drawerButton(tester));
      await tester.pumpAndSettle();
      expect(framed, findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    for (final (name, size, locale, alias) in [
      ('640 en', const Size(640, 450), const Locale('en'), null),
      ('800 zh alias', const Size(800, 450), const Locale('zh'), '主帳號別名'),
    ]) {
      testWidgets('narrow desktop entry does not overflow ($name)', (
        tester,
      ) async {
        await pump(tester, size, locale: locale, alias: alias);
        expect(find.byKey(entry), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }
  });
}
