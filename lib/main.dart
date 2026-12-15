import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart'
    show WindowCloseRequestedEvent;

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/routing/app_router.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/window_state_keeper.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/windows_single_instance.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_storage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/android_app_prefs_sync.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/src/rust/api/capture.dart'
    as rust_capture;
import 'package:genshin_impact_wish_gacha_analyzer/src/rust/api/logging.dart'
    as rust_logging;
import 'package:genshin_impact_wish_gacha_analyzer/src/rust/frb_generated.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/settings.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/layout.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/landscape_input_host.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/legacy_material_bridge.dart';

/// 應用程式入口：初始化 Flutter、Rust bridge（僅 Windows）、視窗管理、log 服務，然後啟動 app；
/// [args] 為原生端帶入的啟動參數（Windows runner 會帶單一執行個體的照常啟動原因）。
///
/// Rust 只提供 Windows 的攔截功能，其他平台不編譯也不載入 Rust 函式庫。
Future<void> main(List<String> args) async {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      if (Platform.isWindows) {
        await RustLib.init();
        await WindowStateKeeper.bootstrap();
      }

      final supportDir = await getApplicationSupportDirectory();
      final logService = await LogService.bootstrap(supportDir);

      // 注意：onError 用 scheduleMicrotask 排到下一個 tick，避免 listener
      // 在處理某條 log 時拋例外被 zone 接住後，又同步 publish 到正在 firing
      // 的 root logger broadcast controller，造成 "Cannot fire new event" 死循環。
      FlutterError.onError = (details) {
        scheduleMicrotask(() {
          Logger('app.error').severe(
            'FlutterError: ${details.exceptionAsString()}',
            details.exception,
            details.stack,
          );
        });
        FlutterError.presentError(details);
      };
      PlatformDispatcher.instance.onError = (e, st) {
        scheduleMicrotask(
          () => Logger('app.error').severe('Uncaught async error', e, st),
        );
        return true;
      };

      if (Platform.isWindows) {
        unawaited(_connectRustLogStream());
      }

      final pkgInfo = await PackageInfo.fromPlatform();

      Logger('app.startup').info(
        'app start v${pkgInfo.version}+${pkgInfo.buildNumber} '
        'on ${Platform.operatingSystem} ${Platform.operatingSystemVersion}, '
        'locale=${Platform.localeName}',
      );
      final singleInstanceFallback = singleInstanceFallbackReason(args);
      if (singleInstanceFallback != null) {
        Logger('app.singleInstance').warning(
          'another instance was running but startup continued '
          'reason=$singleInstanceFallback',
        );
      }

      if (Platform.isWindows) {
        await _cleanupStaleProxy(Logger('app.startup'));
        _restoreProxyOnWindowClose();
      }

      final gachaDir = Directory('${supportDir.path}/gacha_data');
      if (!await gachaDir.exists()) {
        await gachaDir.create(recursive: true);
      }
      final storage = GachaStorage(gachaDir);

      final hoyowikiCacheDir = Directory('${supportDir.path}/hoyowiki_cache');
      if (!await hoyowikiCacheDir.exists()) {
        await hoyowikiCacheDir.create(recursive: true);
      }
      final hoyowikiIndexStorage = HoYoWikiIndexStorage(hoyowikiCacheDir);

      runApp(
        ProviderScope(
          overrides: [
            gachaStorageProvider.overrideWithValue(storage),
            hoyowikiIndexStorageProvider.overrideWithValue(
              hoyowikiIndexStorage,
            ),
            hoyowikiCacheDirProvider.overrideWithValue(hoyowikiCacheDir),
            appVersionProvider.overrideWithValue(pkgInfo.version),
            logServiceProvider.overrideWithValue(logService),
          ],
          child: const MainApp(),
        ),
      );
    },
    (e, st) {
      scheduleMicrotask(
        () => Logger('app.error').severe('Zone uncaught', e, st),
      );
    },
  );
}

/// 還原擷取殘留的系統代理（只在 Windows 呼叫），結果記在 [log] 底下，失敗只記 warning 不拋；
/// [cleanup] 供測試替換 Rust 呼叫。
Future<void> _cleanupStaleProxy(
  Logger log, {
  Future<bool> Function() cleanup = rust_capture.cleanupStaleProxy,
}) async {
  try {
    if (await cleanup()) {
      log.info('cleanup_stale_proxy: stale proxy detected and reset');
    }
  } catch (e, st) {
    log.warning('cleanup_stale_proxy failed', e, st);
  }
}

/// 主視窗要關閉時先還原系統代理：擷取中的代理還原器存在 Rust static 裡，程序結束時不會執行，
/// 不在這裡還原就要等下次開 App 才會清掉。
///
/// 不用 `AppLifecycleListener.onExitRequested`：引擎只在「最後一個頂層視窗」關閉時才問，
/// 但外掛建立的隱藏 GDI+ 視窗也算頂層視窗，那條路永遠不會被呼叫。
void _restoreProxyOnWindowClose() {
  WindowStateKeeper.mainWindow?.addListener((event) async {
    if (event case WindowCloseRequestedEvent(:final request)) {
      // 標題列 ✕／Alt+F4 可延後，還原完才放行；強制關閉時 defer 回 null，只能盡量還原。
      final decision = request.defer();
      await restoreProxyBeforeClose(allowClose: decision?.accept);
    }
  });
}

/// 還原系統代理後呼叫 [allowClose] 放行關閉，還原失敗也照樣放行；[cleanup] 供測試替換 Rust 呼叫。
@visibleForTesting
Future<void> restoreProxyBeforeClose({
  void Function()? allowClose,
  Future<bool> Function() cleanup = rust_capture.cleanupStaleProxy,
}) async {
  final log = Logger('app.exit');
  log.info('window close requested');
  await _cleanupStaleProxy(log, cleanup: cleanup);
  allowClose?.call();
}

/// 訂閱 Rust 端的 log stream，將每條 log 轉發到 Dart logging；只在 Windows 呼叫。
Future<void> _connectRustLogStream() async {
  try {
    rust_logging.startLogStream().listen(
      (event) {
        Logger(
          'rust.${event.target}',
        ).log(_levelFromRust(event.level), event.message);
      },
      onError: (Object e, StackTrace st) {
        Logger('rust.bridge').warning('log stream error', e, st);
      },
    );
    Logger('rust.bridge').info('rust log stream connected');
  } catch (e, st) {
    Logger('rust.bridge').warning('failed to start rust log stream', e, st);
  }
}

/// 將 Rust log level 字串對應到 Dart [Level]。
Level _levelFromRust(String s) => switch (s) {
  'ERROR' => Level.SEVERE,
  'WARN' => Level.WARNING,
  'INFO' => Level.INFO,
  'DEBUG' => Level.FINE,
  _ => Level.FINER,
};

/// App 根元件，負責套用主題、語言與路由設定。
class MainApp extends ConsumerStatefulWidget {
  /// 建立 [MainApp]。
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

/// [MainApp] 的 state，持有 GoRouter 快取。
class _MainAppState extends ConsumerState<MainApp> {
  /// 快取 router 實例，避免每次 build（主題 / 語言切換）時重建並重設到 initialLocation。
  late final GoRouter _router = buildAppRouter();

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      unawaited(ref.read(androidAppPrefsSyncProvider).start());
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      onGenerateTitle: (ctx) {
        final title = AppLocalizations.of(ctx)!.appName;
        if (Platform.isWindows) {
          scheduleMicrotask(() {
            try {
              WindowStateKeeper.mainWindow?.title = title;
            } catch (e, st) {
              Logger('app.window').warning('setTitle failed', e, st);
            }
          });
        }
        return title;
      },
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: themeMode,
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: ref.watch(releasedLocalesProvider),
      localeListResolutionCallback: localeListResolution,
      routerConfig: _router,
      actions: appActions,
      builder: (context, child) =>
          LegacyMaterialBridge(child: LandscapeInputHost(child: child!)),
    );
  }
}
