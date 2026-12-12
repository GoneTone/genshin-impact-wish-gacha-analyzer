import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';

/// 安裝檔下載的 logger。
final _log = Logger('release.download');

/// 讀取安裝位置的 logger。
final _installLog = Logger('release.install');

/// [downloadInstaller] 失敗時拋出的 sealed 類別。
sealed class InstallerDownloadError implements Exception {
  /// 建立 [InstallerDownloadError]。
  const InstallerDownloadError();
}

/// 伺服器回應非 200。
class InstallerDownloadHttp extends InstallerDownloadError {
  /// 建立 [InstallerDownloadHttp]。
  const InstallerDownloadHttp(this.status);

  /// HTTP 狀態碼。
  final int status;
}

/// 連線、串流中斷或寫入暫存檔失敗；原始例外見 log。
class InstallerDownloadNetwork extends InstallerDownloadError {
  /// 建立 [InstallerDownloadNetwork]。
  const InstallerDownloadNetwork();
}

/// 下載內容的 SHA-256 與 release 提供的不符。
class InstallerDigestMismatch extends InstallerDownloadError {
  /// 建立 [InstallerDigestMismatch]。
  const InstallerDigestMismatch();
}

/// release 沒有提供 SHA-256，無法驗證所以不下載。
class InstallerDigestMissing extends InstallerDownloadError {
  /// 建立 [InstallerDigestMissing]。
  const InstallerDigestMissing();
}

/// 下載網址不是 https，拒絕下載。
class InstallerDownloadInsecureUrl extends InstallerDownloadError {
  /// 建立 [InstallerDownloadInsecureUrl]。
  const InstallerDownloadInsecureUrl();
}

/// 下載 [asset] 到 `<dir>/<asset.name>`，邊寫 `.part` 邊算 SHA-256，相符才改名並回傳。
///
/// 任何失敗都會刪除 `.part` 並拋 [InstallerDownloadError]；沒有雜湊或不是 https 時不發請求。
/// [onProgress] 的 `total` 為回應的 Content-Length，未提供時為 0。
/// 等回應標頭或兩段資料之間超過 [inactivityTimeout] 沒有進度就視為斷線，避免卡在下載中。
Future<File> downloadInstaller({
  required http.Client client,
  required InstallerAsset asset,
  required Directory dir,
  required void Function(({int bytes, int total})) onProgress,
  Duration inactivityTimeout = const Duration(seconds: 30),
}) async {
  final expected = asset.sha256;
  if (expected == null) {
    _log.warning('installer digest missing asset=${asset.name}');
    throw const InstallerDigestMissing();
  }
  if (asset.url.scheme != 'https') {
    _log.warning(
      'installer url not https asset=${asset.name} scheme=${asset.url.scheme}',
    );
    throw const InstallerDownloadInsecureUrl();
  }
  final target = File('${dir.path}${Platform.pathSeparator}${asset.name}');
  final part = File('${target.path}.part');
  IOSink? out;
  try {
    await dir.create(recursive: true);
    final response = await client
        .send(http.Request('GET', asset.url))
        .timeout(inactivityTimeout);
    if (response.statusCode != 200) {
      _log.warning(
        'installer download http error asset=${asset.name} status=${response.statusCode}',
      );
      throw InstallerDownloadHttp(response.statusCode);
    }
    final total = response.contentLength ?? 0;
    _log.info('installer download start asset=${asset.name} total=$total');
    late Digest digest;
    final hasher = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback((d) => digest = d.single),
    );
    out = part.openWrite();
    var bytes = 0;
    await for (final chunk in response.stream.timeout(inactivityTimeout)) {
      out.add(chunk);
      hasher.add(chunk);
      bytes += chunk.length;
      onProgress((bytes: bytes, total: total));
    }
    await out.close();
    out = null;
    hasher.close();
    if (digest.toString() != expected) {
      _log.warning(
        'installer digest mismatch asset=${asset.name} bytes=$bytes expected=$expected actual=$digest',
      );
      throw const InstallerDigestMismatch();
    }
    final file = await part.rename(target.path);
    _log.info(
      'installer download done asset=${asset.name} bytes=$bytes total=$total',
    );
    return file;
  } on InstallerDownloadError {
    await _discard(out, part);
    rethrow;
  } on Object catch (e, st) {
    _log.warning('installer download failed asset=${asset.name}', e, st);
    await _discard(out, part);
    throw const InstallerDownloadNetwork();
  }
}

/// 關閉 [out]（Windows 上開著的 handle 會擋住刪除）後刪除 [part]；清理本身的失敗只記 log。
Future<void> _discard(IOSink? out, File part) async {
  try {
    await out?.close();
  } on Object catch (e, st) {
    _log.warning('installer partial sink close failed', e, st);
  }
  try {
    if (await part.exists()) await part.delete();
  } on FileSystemException catch (e, st) {
    _log.warning('installer partial file delete failed', e, st);
  }
}

/// [file] 存在且 SHA-256 等於 [sha256Hex]（不分大小寫）。
Future<bool> installerMatches(File file, String sha256Hex) async {
  try {
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString() == sha256Hex.toLowerCase();
  } on FileSystemException catch (e, st) {
    _log.warning('installer digest check failed', e, st);
    return false;
  }
}

/// PowerShell 視為單引號的字元：`'` 與 U+2018～U+201B 智慧引號。
final _psSingleQuotes = RegExp('[\'‘-‛]');

/// 把 [value] 包成 PowerShell 單引號字串，內含的單引號字元一律成對跳脫。
String _psQuote(String value) =>
    "'${value.replaceAllMapped(_psSingleQuotes, (m) => '${m[0]}${m[0]}')}'";

/// 產生靜默安裝 [installerPath]、等它結束後再啟動 [appExePath] 的 PowerShell 腳本。
///
/// 安裝記錄寫到 [logPath]；`/LOG="..."` 的雙引號是給 Inno Setup 解析含空白路徑用的，其餘一律單引號。
/// 安裝與重開各自 try/catch：任一個 `Start-Process` 失敗（例如 UAC 按「否」）就把錯誤附加到
/// [launcherLogPath]，安裝失敗仍照樣重開 App。
String buildLauncherScript({
  required String installerPath,
  required String logPath,
  required String launcherLogPath,
  required String appExePath,
}) {
  final args = [
    '/SILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/NORESTARTAPPLICATIONS',
    '/NOCANCEL',
    '/LOG="$logPath"',
  ].map(_psQuote).join(',');

  /// 把 [command] 包進 try/catch，失敗時以 [failure] 開頭附加一行到 launcher.log。
  String guarded(String command, String failure) =>
      'try { $command -ErrorAction Stop } catch { '
      'Add-Content -LiteralPath ${_psQuote(launcherLogPath)} -Encoding UTF8 '
      "-Value ('$failure: ' + \$_.Exception.Message) }";
  final install = guarded(
    'Start-Process -FilePath ${_psQuote(installerPath)} -ArgumentList $args -Wait',
    'installer start failed',
  );
  final relaunch = guarded(
    'Start-Process -FilePath ${_psQuote(appExePath)}',
    'app relaunch failed',
  );
  return '$install\n$relaunch';
}

/// 不開主控台視窗、脫離本程序啟動 [exePath]，命令列參數為 [arguments]，工作目錄為 [workingDirectory]。
///
/// 啟動失敗時拋例外；測試以替身取代。
typedef HiddenProcessLauncher =
    void Function(String exePath, String arguments, String workingDirectory);

/// 以隱藏視窗、脫離本程序的 PowerShell 執行 [script]。
///
/// 經 cmd.exe 轉手會讓 PowerShell 在套用 `-WindowStyle Hidden` 前先閃出主控台視窗，所以由 [launch]
/// 直接以不開視窗的方式啟動 powershell.exe；腳本走 `-EncodedCommand`（UTF-16LE base64），避開命令列引號解析。
/// 以 System32 下的完整路徑並以 System32 為工作目錄，免得被工作目錄裡的同名 exe 劫持。
Future<void> startLauncher(
  String script, {
  HiddenProcessLauncher launch = _createHiddenProcess,
}) async {
  final system32 =
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}\\System32';
  final encoded = base64.encode(
    Uint16List.fromList(script.codeUnits).buffer.asUint8List(),
  );
  launch(
    '$system32\\WindowsPowerShell\\v1.0\\powershell.exe',
    '-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand $encoded',
    system32,
  );
}

/// kernel32 `CreateProcessW` 的原生簽名。
typedef _CreateProcessNative =
    Int32 Function(
      Pointer<Utf16> applicationName,
      Pointer<Utf16> commandLine,
      Pointer<Void> processAttributes,
      Pointer<Void> threadAttributes,
      Int32 inheritHandles,
      Uint32 creationFlags,
      Pointer<Void> environment,
      Pointer<Utf16> currentDirectory,
      Pointer<Void> startupInfo,
      Pointer<IntPtr> processInformation,
    );

/// kernel32 `CreateProcessW` 的 Dart 簽名。
typedef _CreateProcessDart =
    int Function(
      Pointer<Utf16> applicationName,
      Pointer<Utf16> commandLine,
      Pointer<Void> processAttributes,
      Pointer<Void> threadAttributes,
      int inheritHandles,
      int creationFlags,
      Pointer<Void> environment,
      Pointer<Utf16> currentDirectory,
      Pointer<Void> startupInfo,
      Pointer<IntPtr> processInformation,
    );

/// [HiddenProcessLauncher] 的預設實作：以 kernel32 `CreateProcessW` 加 `CREATE_NO_WINDOW` 啟動。
///
/// 給子程序一個看不見的主控台（DETACHED_PROCESS 則完全沒有主控台，PowerShell 會自己開一個可見的）。
/// 先帶 `CREATE_BREAKAWAY_FROM_JOB` 脫離 App 所在的 job，免得 App 結束時被一起關掉；
/// job 不允許脫離（ERROR_ACCESS_DENIED）時不帶該旗標再試一次。失敗拋 [ProcessException]。
void _createHiddenProcess(
  String exePath,
  String arguments,
  String workingDirectory,
) {
  const createNoWindow = 0x08000000;
  const createUnicodeEnvironment = 0x00000400;
  const createBreakawayFromJob = 0x01000000;
  const errorAccessDenied = 5;
  // Flutter Windows 只有 64 位元：STARTUPINFOW 為 104 bytes、PROCESS_INFORMATION 為 3 個 IntPtr
  // （hProcess、hThread、pid＋tid），全部清零只填 cb。
  const startupInfoBytes = 104;
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  // isLeaf 讓呼叫之間不切換 VM 狀態，GetLastError 才不會被 VM 內部的系統呼叫蓋掉。
  final createProcess = kernel32
      .lookupFunction<_CreateProcessNative, _CreateProcessDart>(
        'CreateProcessW',
        isLeaf: true,
      );
  final getLastError = kernel32
      .lookupFunction<Uint32 Function(), int Function()>(
        'GetLastError',
        isLeaf: true,
      );
  final closeHandle = kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final application = exePath.toNativeUtf16();
  final commandLine = '"$exePath" $arguments'.toNativeUtf16();
  final directory = workingDirectory.toNativeUtf16();
  final startupInfo = calloc<Uint8>(startupInfoBytes);
  final processInfo = calloc<IntPtr>(3);
  try {
    startupInfo.cast<Uint32>().value = startupInfoBytes;

    /// 以 [flags] 呼叫 `CreateProcessW`；成功回 0，失敗回 GetLastError。
    int create(int flags) {
      final ok = createProcess(
        application,
        commandLine,
        nullptr,
        nullptr,
        0,
        flags,
        nullptr,
        directory,
        startupInfo.cast(),
        processInfo,
      );
      return ok != 0 ? 0 : getLastError();
    }

    const baseFlags = createNoWindow | createUnicodeEnvironment;
    var breakaway = true;
    var error = create(baseFlags | createBreakawayFromJob);
    if (error == errorAccessDenied) {
      _installLog.info('launcher job breakaway denied, retrying without it');
      breakaway = false;
      error = create(baseFlags);
    }
    if (error != 0) {
      throw ProcessException(
        exePath,
        const [],
        'CreateProcessW failed error=$error breakaway=$breakaway',
        error,
      );
    }
    closeHandle(processInfo[0]);
    closeHandle(processInfo[1]);
    _installLog.info(
      'launcher process created pid=${processInfo.cast<Uint32>()[4]} '
      'breakaway=$breakaway',
    );
  } finally {
    calloc
      ..free(application)
      ..free(commandLine)
      ..free(directory)
      ..free(startupInfo)
      ..free(processInfo);
  }
}

/// advapi32 `RegGetValueW` 的原生簽名。
typedef _RegGetValueNative =
    Int32 Function(
      IntPtr hkey,
      Pointer<Utf16> subKey,
      Pointer<Utf16> value,
      Uint32 flags,
      Pointer<Uint32> type,
      Pointer<Void> data,
      Pointer<Uint32> dataBytes,
    );

/// advapi32 `RegGetValueW` 的 Dart 簽名。
typedef _RegGetValueDart =
    int Function(
      int hkey,
      Pointer<Utf16> subKey,
      Pointer<Utf16> value,
      int flags,
      Pointer<Uint32> type,
      Pointer<Void> data,
      Pointer<Uint32> dataBytes,
    );

/// 讀取 Inno Setup 解除安裝項目 `<appId>_is1` 的 `InstallLocation`（HKLM、64 位元檢視）。
///
/// 原樣回傳登錄檔字串（Inno 寫入時通常帶結尾 `\`）；非 Windows、讀不到或空字串時回 null。
String? readInstallLocation(String appId) =>
    _readUninstallValue(appId, 'InstallLocation');

/// 讀取 Inno Setup 解除安裝項目 `<appId>_is1` 的 `DisplayVersion`（安裝的版本號）。
///
/// 非 Windows、讀不到或空字串時回 null。
String? readInstallVersion(String appId) =>
    _readUninstallValue(appId, 'DisplayVersion');

/// 讀取 Inno Setup 解除安裝項目 `<appId>_is1` 的字串值 [name]（HKLM、64 位元檢視）。
String? _readUninstallValue(String appId, String name) {
  if (!Platform.isWindows) return null;
  const hkeyLocalMachine = 0x80000002;
  const rrfRtRegSz = 0x00000002;
  const rrfSubkeyWow6464Key = 0x00010000;
  final subKey =
      'SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\${appId}_is1'
          .toNativeUtf16();
  final valueName = name.toNativeUtf16();
  final dataBytes = calloc<Uint32>();
  Pointer<Uint16> data = nullptr;
  try {
    final regGetValue = DynamicLibrary.open(
      'advapi32.dll',
    ).lookupFunction<_RegGetValueNative, _RegGetValueDart>('RegGetValueW');
    int read(Pointer<Void> buffer) => regGetValue(
      hkeyLocalMachine,
      subKey,
      valueName,
      rrfRtRegSz | rrfSubkeyWow6464Key,
      nullptr,
      buffer,
      dataBytes,
    );
    var status = read(nullptr);
    if (status != 0) {
      _installLog.info('uninstall value not found name=$name status=$status');
      return null;
    }
    data = calloc<Uint16>(dataBytes.value ~/ 2 + 1);
    status = read(data.cast());
    if (status != 0) {
      _installLog.warning(
        'uninstall value read failed name=$name status=$status',
      );
      return null;
    }
    final value = data.cast<Utf16>().toDartString();
    return value.isEmpty ? null : value;
  } on Object catch (e, st) {
    _installLog.warning('uninstall value lookup failed name=$name', e, st);
    return null;
  } finally {
    calloc
      ..free(subKey)
      ..free(valueName)
      ..free(dataBytes);
    if (data != nullptr) calloc.free(data);
  }
}
