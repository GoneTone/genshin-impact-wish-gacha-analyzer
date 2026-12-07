import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show AppExitType;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/windows_installer.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/window_state_keeper.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/windows_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/app_release.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download_phase.dart';

/// 安裝檔下載流程的 logger。
final _downloadLog = Logger('release.download');

/// 安裝與清理流程的 logger。
final _installLog = Logger('release.install');

/// 安裝檔與安裝記錄所在的 `<應用程式快取>/update` 資料夾（不存在時建立）。
///
/// 不自動重試：重試期間 `.future` 一直等待，啟動時的版本檢查會卡在檢查中幾十秒。
final updateDirProvider = FutureProvider<Directory>((ref) async {
  final cache = await getApplicationCacheDirectory();
  return Directory(
    '${cache.path}${Platform.pathSeparator}update',
  ).create(recursive: true);
}, retry: (_, _) => null);

/// 讀取登錄檔記錄的安裝位置；沒有安裝紀錄時回 null。測試 override。
final installLocationProvider = Provider<String? Function()>(
  (ref) =>
      () => readInstallLocation(WindowsInstaller.appId),
);

/// 是否為 release 建置；測試 override。
final isReleaseModeProvider = Provider<bool>((ref) => kReleaseMode);

/// 啟動安裝用的隱藏啟動程式；測試 override。
final launcherStarterProvider = Provider<Future<void> Function(String script)>(
  (ref) => startLauncher,
);

/// 隱藏 App 主視窗；測試 override。
final windowHiderProvider = Provider<void Function()>(
  (ref) =>
      () => WindowStateKeeper.mainWindow?.hide(),
);

/// 重新顯示 App 主視窗；測試 override。
final windowShowerProvider = Provider<void Function()>(
  (ref) =>
      () => WindowStateKeeper.mainWindow?.show(),
);

/// 先隱藏視窗，再把 App log 寫進磁碟，最後走正常關閉流程結束 App；測試 override。
///
/// 關閉收尾要一段時間，先藏起視窗免得使用者以為當機。隱藏或 flush 失敗都只記 log 不擋關閉：
/// 啟動程式已在跑，App 不關的話安裝檔換不了檔案。結束本身失敗時把視窗重新顯示（顯示失敗只記 log），
/// 再把例外丟回呼叫端，免得 App 看不見卻仍在執行。
final appExitProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      ref.read(windowHiderProvider)();
    } on Object catch (e, st) {
      _installLog.warning('window hide before exit failed', e, st);
    }
    try {
      await ref.read(logServiceProvider).flush();
    } on Object catch (e, st) {
      _installLog.warning('app log flush before exit failed', e, st);
    }
    try {
      await ServicesBinding.instance.exitApplication(AppExitType.required);
    } on Object {
      try {
        ref.read(windowShowerProvider)();
      } on Object catch (e, st) {
        _installLog.warning('window show after failed exit failed', e, st);
      }
      rethrow;
    }
  },
);

/// 是否提供軟體內更新：release 建置且電腦上有安裝紀錄（debug 不讀登錄檔）。
final windowsInAppUpdateEligibleProvider = Provider<bool>(
  (ref) =>
      ref.watch(isReleaseModeProvider) &&
      ref.watch(installLocationProvider)() != null,
);

/// 保存 Windows 安裝檔下載進度；沒有進行中的下載時為 null。
class WindowsUpdateProgressNotifier extends Notifier<UpdateDownloadProgress?> {
  @override
  UpdateDownloadProgress? build() => null;

  /// 設定目前進度；null 代表沒有進行中的下載。
  void set(UpdateDownloadProgress? progress) => state = progress;
}

/// Windows 安裝檔下載進度的 provider。
final windowsUpdateProgressProvider =
    NotifierProvider<WindowsUpdateProgressNotifier, UpdateDownloadProgress?>(
      WindowsUpdateProgressNotifier.new,
    );

/// 管理 Windows 安裝檔的下載、沿用、清理與安裝。
class WindowsUpdateNotifier extends Notifier<UpdateDownloadPhase> {
  /// 已下載（或沿用）安裝檔對應的 release；[install] 以它的 digest 重驗。
  AppRelease? _release;

  /// 正在下載安裝檔的 release；下載結束（成功或失敗）後清掉。
  AppRelease? _downloading;

  /// 下載中／已下載安裝檔的版本 tag（例如 `v1.11.0`）；沒有時為 null。
  ///
  /// 一律在改變階段前設定，聽階段變化的畫面讀到的就是新版本。
  String? get tag => (_downloading ?? _release)?.tagName;

  /// [install] 是否已在進行；避免連按兩次啟動兩個安裝程式。
  bool _installing = false;

  @override
  UpdateDownloadPhase build() => UpdateDownloadPhase.idle;

  /// 再次失敗（failed → failed）也通知直接監聽者；畫面看的彙整 provider 不會因此重建。
  @override
  bool updateShouldNotify(
    UpdateDownloadPhase previous,
    UpdateDownloadPhase next,
  ) => previous != next || next == UpdateDownloadPhase.failed;

  /// `update` 資料夾內 [release] 的安裝檔。
  File _installerIn(Directory dir, AppRelease release) => File(
    '${dir.path}${Platform.pathSeparator}${WindowsInstaller.fileName(release.version)}',
  );

  /// 下載 [release] 的安裝檔；只在 idle／failed 時動作，沒有安裝檔或雜湊時直接失敗。
  Future<void> start(AppRelease release) async {
    if (state != UpdateDownloadPhase.idle &&
        state != UpdateDownloadPhase.failed) {
      return;
    }
    final asset = release.installer;
    if (asset == null || asset.sha256 == null) {
      _downloadLog.warning(
        'installer unavailable tag=${release.tagName} '
        'hasAsset=${asset != null} hasDigest=${asset?.sha256 != null}',
      );
      state = UpdateDownloadPhase.failed;
      return;
    }
    _downloading = release;
    state = UpdateDownloadPhase.downloading;
    final progress = ref.read(windowsUpdateProgressProvider.notifier)
      ..set(null);
    _downloadLog.info('installer download requested tag=${release.tagName}');
    try {
      await downloadInstaller(
        client: ref.read(httpClientProvider),
        asset: asset,
        dir: await ref.read(updateDirProvider.future),
        onProgress: progress.set,
      );
      _release = release;
      state = UpdateDownloadPhase.downloaded;
    } on InstallerDownloadError catch (e) {
      _downloadLog.warning(
        'installer download failed tag=${release.tagName} error=${e.runtimeType}',
      );
      state = UpdateDownloadPhase.failed;
    } on Object catch (e, st) {
      _downloadLog.warning(
        'installer download crashed tag=${release.tagName}',
        e,
        st,
      );
      state = UpdateDownloadPhase.failed;
    } finally {
      _downloading = null;
      progress.set(null);
    }
  }

  /// 使用者收起失敗提示：failed 時回到 idle，其他階段不動。
  void dismissFailure() {
    if (state == UpdateDownloadPhase.failed) state = UpdateDownloadPhase.idle;
  }

  /// 沿用 `update` 資料夾內已下載且雜湊相符的 [release] 安裝檔；成功時進入 downloaded 並回 true。
  ///
  /// 同時留有 `install.log` 代表上次安裝沒有完成，把結尾寫進 log 後刪除。
  Future<bool> adoptExisting(AppRelease release) async {
    if (state == UpdateDownloadPhase.downloaded) {
      if (_release?.version == release.version) return true;
      _supersede(release);
    }
    final sha = release.installer?.sha256;
    if (sha == null || state == UpdateDownloadPhase.downloading) return false;
    final dir = await ref.read(updateDirProvider.future);
    final file = _installerIn(dir, release);
    if (!await installerMatches(file, sha)) return false;
    await _reportLeftoverLog(
      dir,
      'install.log',
      'previous install did not complete tag=${release.tagName}',
    );
    // 驗證要一段時間，期間可能已開始下載；交給下載收尾，不搶著改狀態。
    if (state == UpdateDownloadPhase.downloading) return false;
    _release = release;
    state = UpdateDownloadPhase.downloaded;
    _installLog.info('installer adopted tag=${release.tagName}');
    return true;
  }

  /// 若 [dir] 有 [name]，以 [summary] 開頭的 warning 記錄最後 20 行後刪除；讀刪失敗只記 log。
  Future<void> _reportLeftoverLog(
    Directory dir,
    String name,
    String summary,
  ) async {
    final log = File('${dir.path}${Platform.pathSeparator}$name');
    try {
      if (!await log.exists()) return;
      // PowerShell 5.1 的 `Add-Content -Encoding UTF8` 會在檔頭寫 BOM。
      final lines = const LineSplitter().convert(
        utf8
            .decode(await log.readAsBytes(), allowMalformed: true)
            .replaceFirst('\uFEFF', ''),
      );
      final tail = lines.skip(math.max(0, lines.length - 20)).join('\n');
      _installLog.warning('$summary $name tail:\n$tail');
      await log.delete();
    } on FileSystemException catch (e, st) {
      _installLog.warning('leftover log read failed file=$name', e, st);
    }
  }

  /// 刪除 `update` 資料夾內除了 [keep] 安裝檔以外的所有檔案；[keep] 為 null 時全刪。
  ///
  /// 下載或安裝進行中不動作，資料夾不存在時視為沒有檔案。
  Future<void> cleanup({AppRelease? keep}) async {
    if (state == UpdateDownloadPhase.downloading || _installing) return;
    final dir = await ref.read(updateDirProvider.future);
    final keepName = keep == null
        ? null
        : WindowsInstaller.fileName(keep.version);
    if (_release != null && _release!.version != keep?.version) {
      _supersede(keep);
    }
    // launcher.log 只在啟動程式失敗時才會出現；不論有沒有安裝檔可沿用，都要先回報再刪。
    await _reportLeftoverLog(
      dir,
      'launcher.log',
      'previous install launcher failed',
    );
    try {
      await for (final entry in dir.list()) {
        final name = entry.path.split(Platform.pathSeparator).last;
        if (entry is! File || name == keepName) continue;
        try {
          await entry.delete();
          _installLog.info('update dir cleanup deleted file=$name');
        } on FileSystemException catch (e, st) {
          _installLog.warning('update dir cleanup failed file=$name', e, st);
        }
      }
    } on PathNotFoundException {
      _installLog.info('update dir cleanup skipped: directory missing');
    }
  }

  /// 重驗已下載的安裝檔後啟動靜默安裝並結束 App，由啟動程式在安裝完重開安裝位置的新版。
  ///
  /// 非 downloaded、祈願紀錄更新／擷取中或已在安裝時不動作；重驗失敗或沒有安裝位置時進入 failed。
  Future<void> install() async {
    final release = _release;
    if (_installing ||
        state != UpdateDownloadPhase.downloaded ||
        release == null) {
      _installLog.info(
        'install skipped phase=${state.name} installing=$_installing',
      );
      return;
    }
    if (ref.read(gachaRepositoryProvider).progress != null) {
      _installLog.info(
        'install skipped tag=${release.tagName}: gacha update in progress',
      );
      return;
    }
    _installing = true;
    try {
      final dir = await ref.read(updateDirProvider.future);
      final file = _installerIn(dir, release);
      final location = ref.read(installLocationProvider)();
      _installLog.info(
        'install start tag=${release.tagName} '
        'installer=${WindowsInstaller.fileName(release.version)} '
        'installLocation=${location != null}',
      );
      if (location == null) {
        _installLog.warning('install location missing tag=${release.tagName}');
        _fail();
        return;
      }
      final appExe = location.endsWith(r'\')
          ? '$location${WindowsInstaller.exeName}'
          : '$location\\${WindowsInstaller.exeName}';
      final script = buildLauncherScript(
        installerPath: file.path,
        logPath: '${dir.path}${Platform.pathSeparator}install.log',
        launcherLogPath: '${dir.path}${Platform.pathSeparator}launcher.log',
        appExePath: appExe,
      );
      // 檔案在使用者可寫的資料夾、即將以管理員身分執行，所以啟動前一刻再驗一次。
      if (!await installerMatches(file, release.installer!.sha256!)) {
        final exists = await file.exists();
        _installLog.warning(
          'installer re-verification failed before install '
          'tag=${release.tagName} exists=$exists',
        );
        try {
          if (exists) await file.delete();
        } on FileSystemException catch (e, st) {
          _installLog.warning('tampered installer delete failed', e, st);
        }
        _release = null;
        _fail();
        return;
      }
      await ref.read(launcherStarterProvider)(script);
      _installLog.info('install launcher started tag=${release.tagName}');
    } on Object catch (e, st) {
      _installLog.warning(
        'install launcher failed tag=${release.tagName}',
        e,
        st,
      );
      _fail();
      return;
    }
    // 啟動程式已在跑，不重設 _installing，免得使用者再啟動第二個安裝程式。
    try {
      await ref.read(appExitProvider)();
    } on Object catch (e, st) {
      _installLog.warning(
        'app exit after launcher failed tag=${release.tagName}',
        e,
        st,
      );
    }
  }

  /// 本次下載的安裝檔已被 [next]（null 代表已是最新版）取代：丟掉它並回到 idle，讓「更新」改下載新版。
  void _supersede(AppRelease? next) {
    _installLog.info(
      'downloaded installer superseded old=${_release?.tagName} '
      'new=${next?.tagName}',
    );
    _release = null;
    if (state == UpdateDownloadPhase.downloaded) {
      state = UpdateDownloadPhase.idle;
    }
  }

  /// 安裝無法進行：進入 failed 並允許之後重新下載、安裝。
  void _fail() {
    _installing = false;
    state = UpdateDownloadPhase.failed;
  }
}

/// Windows 安裝檔下載與安裝狀態的 provider。
final windowsUpdateProvider =
    NotifierProvider<WindowsUpdateNotifier, UpdateDownloadPhase>(
      WindowsUpdateNotifier.new,
    );
