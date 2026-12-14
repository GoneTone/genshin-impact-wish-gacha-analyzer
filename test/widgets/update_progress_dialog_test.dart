import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/update_progress_dialog.dart';

import '../helpers/no_game_dir.dart';

/// [GachaRepository] 測試替身：build 回傳固定進度，不做任何真實 I/O。
class _FakeGachaRepository extends GachaRepository {
  /// 建立固定進度為 [_progress] 的替身。
  _FakeGachaRepository(this._progress);

  /// 替身回報的固定進度。
  final UpdateProgress? _progress;

  @override
  GachaState build() => GachaState(progress: _progress, isBootstrapping: false);

  @override
  Future<void> cancelCapture() async {}
}

/// 以 [width] 寬的視窗渲染 [UpdateProgressDialog]，進度固定為 [progress]。
Future<void> _pumpDialog(
  WidgetTester tester, {
  required UpdateProgress progress,
  double width = 800,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        noGameDirOverride,
        gachaRepositoryProvider.overrideWith(
          () => _FakeGachaRepository(progress),
        ),
      ],
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh', 'Hant'),
        home: const Scaffold(body: Center(child: UpdateProgressDialog())),
      ),
    ),
  );
  // LinearProgressIndicator 是無限動畫，不能 pumpAndSettle。
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final progress in const <UpdateProgress>[
    Preparing(),
    WaitingForCapture(),
  ]) {
    testWidgets('no close button while running (${progress.runtimeType})', (
      tester,
    ) async {
      await _pumpDialog(tester, progress: progress);
      expect(find.byType(AppDialogCloseButton), findsNothing);
    });
  }

  const link = '已經開啟祈願歷史記錄，卻一直沒有反應？';
  const unavailable = '無法啟動攔截程式（可能是憑證被拒絕或連接埠被佔用），改為只從遊戲網頁快取偵測。請在遊戲中開啟祈願歷史記錄頁。';
  const unavailableNoDir =
      '無法啟動攔截程式（可能是憑證被拒絕或連接埠被佔用），也找不到遊戲資料夾。請按下方「選擇遊戲資料夾」手動指定。';
  const chooseGameDir = '選擇遊戲資料夾';

  testWidgets('waiting dialog shows the manual input link on desktop', (
    tester,
  ) async {
    await _pumpDialog(tester, progress: const WaitingForCapture());
    expect(find.text('手動輸入祈願記錄網址'), findsOneWidget);
    await tester.tap(find.text('手動輸入祈願記錄網址'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets(
    'waiting shows the not-detected link that opens the help dialog',
    (tester) async {
      await _pumpDialog(tester, progress: const WaitingForCapture());
      expect(find.text(unavailable), findsNothing);
      expect(find.text(chooseGameDir), findsNothing);
      await tester.tap(find.text(link));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('偵測不到祈願歷史記錄'), findsOneWidget);
    },
  );

  testWidgets('captureUnavailable shows the warning and keeps the link', (
    tester,
  ) async {
    await _pumpDialog(
      tester,
      progress: const WaitingForCapture(captureUnavailable: true),
    );
    expect(find.text(unavailable), findsOneWidget);
    expect(find.text(link), findsOneWidget);
    expect(find.text(chooseGameDir), findsNothing);
  });

  testWidgets(
    'captureUnavailable without game dir swaps the link for a button',
    (tester) async {
      await _pumpDialog(
        tester,
        progress: const WaitingForCapture(
          captureUnavailable: true,
          gameDirMissing: true,
        ),
      );
      expect(find.text(unavailableNoDir), findsOneWidget);
      expect(find.text(unavailable), findsNothing);
      expect(find.text(chooseGameDir), findsOneWidget);
      expect(find.text(link), findsNothing);
    },
  );

  for (final progress in const [
    WaitingForCapture(isFallback: true, captureUnavailable: true),
    WaitingForCapture(captureUnavailable: true, gameDirMissing: true),
  ]) {
    testWidgets('does not overflow at 360 px wide ($progress)', (tester) async {
      await _pumpDialog(tester, progress: progress, width: 360);
      expect(tester.takeException(), isNull);
    });
  }
  _registerOpenTests();
}

/// 以按鈕開啟 [UpdateProgressDialog]，進度初始為 [initial]，回傳 container 供操作 repository。
Future<ProviderContainer> _pumpOpenedDialog(
  WidgetTester tester, {
  required UpdateProgress? initial,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        noGameDirOverride,
        gachaRepositoryProvider.overrideWith(
          () => _FakeGachaRepository(initial),
        ),
      ],
      child: MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh', 'Hant'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => const UpdateProgressDialog(),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // LinearProgressIndicator 是無限動畫，不能 pumpAndSettle。
  await tester.pump(const Duration(milliseconds: 300));
  return ProviderScope.containerOf(tester.element(find.text('open')));
}

void _registerOpenTests() {
  testWidgets('進度在 dialog 建構前就已清空 → dialog 自己關掉，不留空白框', (tester) async {
    await _pumpOpenedDialog(tester, initial: null);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(UpdateProgressDialog), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('開啟時進度非 null（轉換資料語言）→ 不提早關，清空後才關', (tester) async {
    final container = await _pumpOpenedDialog(
      tester,
      initial: const ConvertingDataLanguage(),
    );
    expect(find.byType(UpdateProgressDialog), findsOneWidget);

    container.read(gachaRepositoryProvider.notifier).clearProgress();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(UpdateProgressDialog), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  group('保留期缺口提示', () {
    testWidgets('retentionGapBanners 非空 → 顯示缺口提示並列出卡池名稱', (tester) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 3,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          hoYoWikiImagesDownloaded: 0,
          retentionGapBanners: const [
            'gachaTypeCharacter',
            'gachaTypeStandard',
          ],
        ),
      );
      expect(find.textContaining('角色活動祈願、常駐祈願超過 6 個月沒有抓取記錄'), findsOneWidget);
    });

    testWidgets('retentionGapBanners 為空 → 不顯示缺口提示', (tester) async {
      await _pumpDialog(
        tester,
        progress: UpdateCompleted(
          totalNewRecords: 3,
          failedBanners: const [],
          updatedAt: DateTime.utc(2026),
          hoYoWikiImagesDownloaded: 0,
        ),
      );
      expect(find.textContaining('6 個月'), findsNothing);
    });
  });
}
