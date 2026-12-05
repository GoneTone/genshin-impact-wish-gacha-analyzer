import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_adb/flutter_adb.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/android/adb_shell_client.dart';

/// 本檔的 logger。
final _log = Logger('capture.adb');

/// 本機 loopback 位址：配對一律用它，連線時也先試它。
const _loopback = '127.0.0.1';

/// TCP 試連的逾時。
const _probeTimeout = Duration(seconds: 1);

/// 單一指令最長等待時間。
const _commandTimeout = Duration(seconds: 20);

/// 連線（含 TLS 握手）最長等待時間；`flutter_adb` 等裝置回應時沒有逾時。
const _connectTimeout = Duration(seconds: 10);

/// 中斷連線、送出關閉串流最長等待時間；連線已斷時 `flutter_adb` 的 flush 可能一直不回來。
const _closeTimeout = Duration(seconds: 2);

/// 在獨立的 error zone 執行 [body]，結果照常交回呼叫端。
///
/// `flutter_adb` 寫 socket 時只 `add` 不等結果，連線斷掉後（例如玩家關掉無線偵錯）寫入失敗的
/// `Broken pipe` 會落到建立 socket 的 zone 變成未處理錯誤；在這裡建立連線，那些錯誤就只記 log。
/// 結果用外面建立的 [Completer] 交回，因為 error zone 裡建立的 future 出錯時傳不到 zone 外。
///
/// `flutter_adb` 連線失敗時只用 `print` 印出原因，這裡一併攔下寫進 log。
@visibleForTesting
Future<T> guardAdbZone<T>(Future<T> Function() body) {
  final result = Completer<T>();
  runZonedGuarded(
    () async {
      try {
        result.complete(await body());
      } catch (e, st) {
        if (!result.isCompleted) result.completeError(e, st);
      }
    },
    // SocketException 的字串帶連線對象的位址，連 Wi‑Fi IP 時會是玩家的 LAN IP；
    // 全域的 sanitizeLogMessage 不遮 IPv4（會誤遮版本號），所以這裡自己遮掉再寫入。
    (e, st) => _log.info(
      'adb socket error type=${e.runtimeType} detail="${maskHost('$e')}"',
      null,
      st,
    ),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) =>
          _log.info('adb library: ${maskHost(line)}'),
    ),
  );
  return result.future;
}

/// 遮掉 socket 錯誤訊息裡的連線對象位址（`address = ...`、`host: ...`），避免 LAN IP 進 log。
@visibleForTesting
String maskHost(String text) => text.replaceAllMapped(
  RegExp(r'(address = |host: )[^,\s)]+'),
  (m) => '${m[1]}***',
);

/// TCP 試連的結果。
enum TcpProbe {
  /// 連線被拒或其他 socket 錯誤。
  refused,

  /// 逾時沒有回應。
  timeout,

  /// 連得上。
  ok,
}

/// TCP 試連的結果與作業系統錯誤碼（`refused` 時用來分辨沒人聽 111 與被系統擋 1／13 等）。
typedef TcpProbeResult = ({TcpProbe result, int? errno});

/// 試連 [host]:[port]，連上就立刻關閉；用來分辨 adb 連線失敗是卡在 TCP 還是握手。
Future<TcpProbeResult> probeTcp(
  String host,
  int port, {
  Duration timeout = _probeTimeout,
}) async {
  try {
    final socket = await Socket.connect(host, port, timeout: timeout);
    socket.destroy();
    return (result: TcpProbe.ok, errno: null);
  } on SocketException catch (e) {
    // Socket.connect 的逾時也是丟 SocketException，只能靠訊息分辨。
    if (e.message.contains('timed out')) {
      return (result: TcpProbe.timeout, errno: null);
    }
    return (result: TcpProbe.refused, errno: e.osError?.errorCode);
  }
}

/// 從 [interfaces] 取出 Wi‑Fi（名稱 `wlan` 開頭）介面上非 link-local 的 IPv4 位址，保持原順序。
List<String> pickWifiIpv4(Iterable<NetworkInterface> interfaces) => [
  for (final interface in interfaces)
    if (interface.name.startsWith('wlan'))
      for (final address in interface.addresses)
        if (address.type == InternetAddressType.IPv4 && !address.isLinkLocal)
          address.address,
];

/// 列出裝置的 Wi‑Fi IPv4 位址；列舉失敗的例外交給 [connectViaHosts] 處理（只試 loopback）。
Future<List<String>> wifiIpv4Addresses() async =>
    pickWifiIpv4(await NetworkInterface.list(type: InternetAddressType.IPv4));

/// 依序用 loopback 與 [wifiHosts] 的位址連 [port]：先 [probe] 試連，通了才 [handshake]。
///
/// 試連或握手失敗（含例外、逾時）都換下一個位址；第一個連上的 session 直接回傳，全失敗回 null。
/// [isAborted] 為 true 後不再試下一個位址。
/// 部分裝置（例如 Honor MagicOS）的系統疑似擋掉 App 從 loopback 連 adb，但 Wi‑Fi IP 可以。
@visibleForTesting
Future<AdbSession?> connectViaHosts(
  int port, {
  required Future<List<String>> Function() wifiHosts,
  required Future<TcpProbeResult> Function(String host, int port) probe,
  required Future<AdbSession?> Function(String host, int port) handshake,
  bool Function() isAborted = _never,
}) async {
  List<String> wifi;
  try {
    wifi = await wifiHosts();
  } catch (e, st) {
    _log.info('list wifi addresses failed', e, st);
    wifi = const [];
  }
  _log.info('adb connect candidates port=$port wifi=${wifi.length}');
  for (final host in [_loopback, ...wifi]) {
    final via = host == _loopback ? 'loopback' : 'wifi';
    if (isAborted()) {
      _log.info('adb connect aborted before via=$via port=$port');
      return null;
    }
    final tcp = await probe(host, port);
    final errno = tcp.errno == null ? '' : ' errno=${tcp.errno}';
    _log.info(
      'adb tcp probe via=$via port=$port result=${tcp.result.name}$errno',
    );
    if (tcp.result != TcpProbe.ok) continue;
    AdbSession? session;
    try {
      session = await handshake(host, port);
    } catch (e, st) {
      _log.info('adb handshake error via=$via port=$port', e, st);
      continue;
    }
    if (session == null) {
      _log.info('adb handshake failed via=$via port=$port');
      continue;
    }
    _log.info('adb connected via=$via port=$port');
    return session;
  }
  return null;
}

/// [connectViaHosts] 預設的取消檢查：永不取消。
bool _never() => false;

/// 以 `flutter_adb` 實作的 [AdbSession]。
class FlutterAdbSession implements AdbSession {
  /// 包住已連上的 [_connection]；[timeout] 為單一指令的等待上限。
  FlutterAdbSession(this._connection, {this.timeout = _commandTimeout});

  /// 底層連線。
  final AdbConnection _connection;

  /// 單一指令的等待上限。
  final Duration timeout;

  @override
  Future<Uint8List> shell(String command) async {
    final stream = await _connection.open('shell:$command').timeout(timeout);
    final out = BytesBuilder(copy: false);
    final done = Completer<void>();
    final sub = stream.onPayload.listen(
      out.add,
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await done.future.timeout(timeout);
    } on TimeoutException {
      // 沒關掉的話裝置端串流一直開著，flutter_adb 下一個串流可能拿到重複的 localId。
      try {
        await stream.sendClose().timeout(_closeTimeout);
      } catch (_) {}
      rethrow;
    } finally {
      await sub.cancel();
    }
    return out.takeBytes();
  }

  @override
  Future<void> close() async {
    await _disconnect(_connection);
  }
}

/// 中斷 [connection]；連線已斷時最多等 [_closeTimeout]。
Future<void> _disconnect(AdbConnection connection) async {
  try {
    await connection.disconnect().timeout(_closeTimeout);
  } catch (e, st) {
    _log.info('adb disconnect failed', e, st);
  }
}

/// 用 [crypto] 連到本機 [port] 的無線偵錯（先 loopback、再 Wi‑Fi IP）；連不上時回 null。
///
/// [isAborted] 為 true 後不再試下一個位址。
Future<AdbSession?> connectFlutterAdb(
  AdbCrypto crypto,
  int port, {
  bool Function() isAborted = _never,
}) => guardAdbZone(
  () => connectViaHosts(
    port,
    wifiHosts: wifiIpv4Addresses,
    probe: probeTcp,
    handshake: (host, port) => handshakeWith(AdbConnection(host, port, crypto)),
    isAborted: isAborted,
  ),
);

/// 讓 [connection] 完成 TLS／認證握手；握手失敗回 null，逾時照常丟出，兩者都會先中斷連線。
@visibleForTesting
Future<AdbSession?> handshakeWith(
  AdbConnection connection, {
  Duration timeout = _connectTimeout,
}) async {
  try {
    if (await connection.connect().timeout(timeout)) {
      return FlutterAdbSession(connection);
    }
  } catch (_) {
    await _disconnect(connection);
    rethrow;
  }
  await _disconnect(connection);
  return null;
}

/// 用配對碼和本機 [port] 的配對服務配對；任何失敗都回 false。
Future<bool> pairWithCode({
  required AdbCrypto crypto,
  required int port,
  required String code,
}) async {
  try {
    return await AdbPairing.pair(_loopback, port, code, crypto);
  } catch (e) {
    _log.warning('adb pairing error=${e.runtimeType}');
    return false;
  }
}

/// 保存無線偵錯配對用的 RSA 金鑰（`flutter_secure_storage` 加密）。
class AdbKeyStore {
  /// 建立金鑰保存；[storage] 僅供測試替換。
  AdbKeyStore({FlutterSecureStorage storage = const FlutterSecureStorage()})
    : _storage = storage;

  /// secure storage 的 key。
  static const _key = 'adb.keypair.v1';

  /// 金鑰在裝置「已配對的裝置」清單顯示的名稱。
  ///
  /// 系統讀名稱時遇到空白就截斷，所以不能有空格。
  static const keyName = 'genshin-wish-analyzer';

  /// 底層 secure storage。
  final FlutterSecureStorage _storage;

  /// 讀出保存的金鑰 JSON；讀取失敗視為沒有金鑰。
  Future<String?> _read() async {
    try {
      return await _storage.read(key: _key);
    } catch (e) {
      _log.warning('adb key read failed error=${e.runtimeType}');
      return null;
    }
  }

  /// 是否已有配對用的金鑰。
  Future<bool> hasKey() async => await _read() != null;

  /// 讀出已保存的金鑰；沒有、讀不到或內容損壞時回 null（不會產生新的）。
  Future<AdbCrypto?> load() async {
    final stored = await _read();
    if (stored == null) return null;
    try {
      final map = jsonDecode(stored) as Map<String, dynamic>;
      return AdbCrypto(
        keyPair: AdbCrypto.keyPairFromStorageMap(map),
        adbKeyName: keyName,
      );
    } catch (e) {
      _log.warning('adb key corrupt error=${e.runtimeType}');
      return null;
    }
  }

  /// 讀出金鑰；沒有就產生一組新的並保存（RSA 2048 在背景 isolate 產生）。只在配對時用。
  Future<AdbCrypto> loadOrCreate() async {
    final existing = await load();
    if (existing != null) return existing;
    final keyPair = await Isolate.run(AdbCrypto.generateAdbKeyPair);
    final crypto = AdbCrypto(keyPair: keyPair, adbKeyName: keyName);
    await _storage.write(
      key: _key,
      value: jsonEncode(crypto.exportKeyPairForStorage()),
    );
    _log.info('adb key generated');
    return crypto;
  }

  /// 刪除金鑰（解除配對）。
  Future<void> delete() => _storage.delete(key: _key);
}

/// 提供 [AdbKeyStore]，測試可 override。
final adbKeyStoreProvider = Provider<AdbKeyStore>((ref) => AdbKeyStore());

/// 配對流程用的 ADB 操作（自動讀出或產生金鑰）；測試以替身取代。
class AdbPairingOps {
  /// 建立操作；[keyStore] 提供配對金鑰。
  AdbPairingOps(this.keyStore);

  /// 配對金鑰保存。
  final AdbKeyStore keyStore;

  /// 用配對碼與本機 [port] 的配對服務配對。
  Future<bool> pair(int port, String code) async => pairWithCode(
    crypto: await keyStore.loadOrCreate(),
    port: port,
    code: code,
  );

  /// 連到本機 [port] 的無線偵錯；讀不到金鑰時視為連不上（新金鑰沒配對過，連了也沒用）。
  Future<AdbSession?> connect(int port) async {
    final crypto = await keyStore.load();
    return crypto == null ? null : connectFlutterAdb(crypto, port);
  }
}

/// 提供 [AdbPairingOps]，測試可 override。
final adbPairingOpsProvider = Provider<AdbPairingOps>(
  (ref) => AdbPairingOps(ref.watch(adbKeyStoreProvider)),
);
