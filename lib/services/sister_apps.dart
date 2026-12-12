import 'dart:io';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/windows_update.dart'
    as windows_update;

/// 本服務的 logger。
final _log = Logger('app.gameVersions');

/// 檢查 [path] 檔案是否存在。
bool _defaultFileExists(String path) => File(path).existsSync();

/// 以 detached 方式啟動 [exePath]，工作目錄設為 exe 所在資料夾。
Future<void> _defaultStartDetached(String exePath) => Process.start(
  exePath,
  const [],
  mode: ProcessStartMode.detached,
  workingDirectory: File(exePath).parent.path,
);

/// 其他遊戲版本在這台裝置上的安裝狀態。
class InstallStatus {
  /// 建立 [InstallStatus]。
  const InstallStatus({required this.installed, this.version});

  /// 沒有安裝。
  static const notInstalled = InstallStatus(installed: false);

  /// 是否已安裝。
  final bool installed;

  /// 已安裝的版本號；沒有安裝或讀不到時為 null。
  final String? version;
}

/// 偵測與開啟同一位開發者的其他遊戲版本（只接受 [kGameVersions] 裡的項目）。
///
/// Android 經 Kotlin `SisterAppsChannel`（套件白名單）；Windows 讀 Inno Setup 安裝位置並
/// 確認 exe 存在。所有失敗都記 log 並視為沒有安裝／開啟失敗，不往外丟。
class SisterApps {
  /// 建立 [SisterApps]；Windows 相關函式可替換，供測試使用。
  SisterApps({
    required this.isAndroid,
    String? Function(String appId) readInstallLocation =
        windows_update.readInstallLocation,
    String? Function(String appId) readInstallVersion =
        windows_update.readInstallVersion,
    bool Function(String path) fileExists = _defaultFileExists,
    Future<void> Function(String exePath) startDetached = _defaultStartDetached,
  }) : _readInstallLocation = readInstallLocation,
       _readInstallVersion = readInstallVersion,
       _fileExists = fileExists,
       _startDetached = startDetached;

  /// 與 Kotlin 端約定的 channel 名稱。
  static const channelName = 'tw.reh.genshin.gacha/sister_apps';

  /// 平台 channel。
  static const _channel = MethodChannel(channelName);

  /// 是否在 Android 上執行。
  final bool isAndroid;

  /// 讀 Inno Setup 安裝位置。
  final String? Function(String appId) _readInstallLocation;

  /// 讀 Inno Setup 安裝的版本號。
  final String? Function(String appId) _readInstallVersion;

  /// 檢查檔案是否存在。
  final bool Function(String path) _fileExists;

  /// detached 啟動 exe。
  final Future<void> Function(String exePath) _startDetached;

  /// [v] 在這台裝置上的安裝狀態與版本號。
  Future<InstallStatus> installStatus(GameVersion v) async {
    final status = isAndroid
        ? await _androidStatus(v)
        : _windowsExe(v) == null
        ? InstallStatus.notInstalled
        : InstallStatus(
            installed: true,
            version: _readInstallVersion(v.windowsAppId),
          );
    _log.info(
      'install check ${_target(v)} installed=${status.installed} '
      'version=${status.version}',
    );
    return status;
  }

  /// 經 Kotlin 端取得 [v] 的安裝狀態；失敗時記 warning 並視為沒有安裝。
  Future<InstallStatus> _androidStatus(GameVersion v) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'installStatus',
        {'package': v.playPackage},
      );
      if (result?['installed'] != true) return InstallStatus.notInstalled;
      final version = result?['version'];
      return InstallStatus(
        installed: true,
        version: version is String && version.isNotEmpty ? version : null,
      );
    } on PlatformException catch (e, st) {
      _log.warning('installStatus failed package=${v.playPackage}', e, st);
    } on MissingPluginException {
      _log.warning('installStatus unavailable: no platform implementation');
    }
    return InstallStatus.notInstalled;
  }

  /// 開啟已安裝的 [v]；沒有安裝或啟動失敗時回 false。
  Future<bool> open(GameVersion v) async {
    if (isAndroid) {
      final ok = await _invoke('launch', v);
      _log.info('open ${_target(v)} ok=$ok');
      return ok;
    }
    final exe = _windowsExe(v);
    if (exe == null) {
      _log.warning('open skipped: not installed ${_target(v)}');
      return false;
    }
    try {
      await _startDetached(exe);
      _log.info('open ${_target(v)} ok=true');
      return true;
    } catch (e, st) {
      _log.warning('open failed ${_target(v)}', e, st);
      return false;
    }
  }

  /// [v] 已安裝的 exe 完整路徑；沒有安裝時回 null。
  String? _windowsExe(GameVersion v) {
    final location = _readInstallLocation(v.windowsAppId);
    if (location == null) return null;
    final exe = location.endsWith('\\')
        ? '$location${v.windowsExeName}'
        : '$location\\${v.windowsExeName}';
    return _fileExists(exe) ? exe : null;
  }

  /// 呼叫 Kotlin 端 [method]（參數為 [v] 的套件名稱），失敗時記 warning 並回 false。
  Future<bool> _invoke(String method, GameVersion v) async {
    try {
      return await _channel.invokeMethod<bool>(method, {
            'package': v.playPackage,
          }) ??
          false;
    } on PlatformException catch (e, st) {
      _log.warning('$method failed package=${v.playPackage}', e, st);
    } on MissingPluginException {
      _log.warning('$method unavailable: no platform implementation');
    }
    return false;
  }

  /// log 用的目標描述（Android 帶套件名稱、Windows 帶 AppId）。
  String _target(GameVersion v) =>
      isAndroid ? 'package=${v.playPackage}' : 'appId=${v.windowsAppId}';
}
