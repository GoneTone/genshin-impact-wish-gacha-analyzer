import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_adb/adb_connection.dart';
import 'package:flutter_adb/adb_protocol.dart';
import 'package:flutter_adb/adb_stream.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/android/adb_shell_client.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/android/flutter_adb_session.dart';

/// 開出的串流永遠不回應的連線替身，記錄送出的訊息。
class _SilentConnection implements AdbConnection {
  /// 送出的訊息。
  final sent = <Uint8List>[];

  @override
  Future<AdbStream> open(String destination) async =>
      AdbStream(1, this)..remoteId = 9;

  @override
  Future<void> sendMessage(Uint8List messageData, {bool flush = false}) async =>
      sent.add(messageData);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 中斷連線永遠不回來的連線替身（連線已斷時 flush 卡住）。
class _HangingConnection implements AdbConnection {
  @override
  Future<bool> disconnect() => Completer<bool>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('timed-out shell closes its stream on the device side', () async {
    // 不送 CLSE 的話裝置端串流一直開著，下一個串流可能拿到相同的 localId。
    final conn = _SilentConnection();
    final session = FlutterAdbSession(
      conn,
      timeout: const Duration(milliseconds: 10),
    );
    await expectLater(session.shell('id'), throwsA(anything));
    expect(conn.sent, [AdbProtocol.generateClose(1, 9)]);
  });

  test('close gives up when disconnect hangs', () async {
    // 連線斷掉後中斷連線不回來，會讓取消等待、重連整個卡住。
    final session = FlutterAdbSession(_HangingConnection());
    await session.close().timeout(const Duration(seconds: 5));
  });

  test('guarded zone logs stray socket errors and still returns', () async {
    // flutter_adb 寫入已斷線的 socket 時錯誤沒人接（Broken pipe），不能變成未處理錯誤。
    final records = <LogRecord>[];
    final sub = Logger('capture.adb').onRecord.listen(records.add);
    final value = await guardAdbZone(() async {
      unawaited(Future<void>.error(const SocketExceptionStub()));
      return 7;
    });
    await Future<void>.delayed(Duration.zero);
    expect(value, 7);
    expect(records.single.message, startsWith('adb socket error'));
    await sub.cancel();
  });

  test('guarded zone passes errors of the body to the caller', () async {
    await expectLater(
      guardAdbZone<int>(() async => throw StateError('x')),
      throwsStateError,
    );
  });

  test('guarded zone logs prints from flutter_adb', () async {
    final records = <LogRecord>[];
    final sub = Logger('capture.adb').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    final value = await guardAdbZone(() async {
      // 模擬 flutter_adb 內部用 print 印出的錯誤。
      // ignore: avoid_print
      print('Failed to connect to ADB: x');
      return 1;
    });
    expect(value, 1);
    expect(
      records.map((r) => r.message),
      contains('adb library: Failed to connect to ADB: x'),
    );
  });

  test('guarded zone masks the host in stray socket errors', () async {
    final records = <LogRecord>[];
    final sub = Logger('capture.adb').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    await guardAdbZone(() async {
      unawaited(
        Future<void>.error(
          SocketException(
            'Broken pipe',
            address: InternetAddress('192.168.8.200'),
            port: 5555,
          ),
        ),
      );
      return 0;
    });
    await Future<void>.delayed(Duration.zero);
    expect(records, isNotEmpty);
    for (final r in records) {
      expect('${r.message} ${r.error}', isNot(contains('192.168.')));
    }
  });

  test('guarded zone masks the host in flutter_adb prints', () async {
    final records = <LogRecord>[];
    final sub = Logger('capture.adb').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    await guardAdbZone(() async {
      // ignore: avoid_print
      print(
        'Failed to connect to ADB: SocketException: Connection failed '
        '(OS Error: Connection refused, errno = 111), '
        'address = 192.168.8.200, port = 5555',
      );
      return 0;
    });
    final message = records.single.message;
    expect(message, contains('address = ***'));
    expect(message, contains('errno = 111'));
    expect(message, isNot(contains('192.168.')));
  });

  group('connectViaHosts', () {
    late List<LogRecord> records;
    late StreamSubscription<LogRecord> sub;
    late List<String> probed;
    late List<String> handshaken;

    setUp(() {
      records = [];
      probed = [];
      handshaken = [];
      sub = Logger('capture.adb').onRecord.listen(records.add);
    });
    tearDown(() => sub.cancel());

    /// 依位址回傳試連結果與握手結果的連線。
    Future<AdbSession?> connect({
      List<String> wifi = const ['192.168.8.200'],
      bool wifiThrows = false,
      bool Function()? isAborted,
      Map<String, TcpProbeResult> probes = const {},
      Map<String, Object?> handshakes = const {},
    }) => connectViaHosts(
      5555,
      wifiHosts: () async {
        if (wifiThrows) throw const SocketExceptionStub();
        return wifi;
      },
      probe: (host, port) async {
        probed.add(host);
        return probes[host] ?? (result: TcpProbe.ok, errno: null);
      },
      handshake: (host, port) async {
        handshaken.add(host);
        final result = handshakes[host];
        if (result is Exception) throw result;
        return result as AdbSession?;
      },
      isAborted: isAborted ?? () => false,
    );

    test('tries loopback first and stops when it connects', () async {
      final session = _FakeSession();
      final result = await connect(handshakes: {'127.0.0.1': session});
      expect(result, same(session));
      expect(handshaken, ['127.0.0.1']);
      expect(
        records.map((r) => r.message),
        contains('adb connected via=loopback port=5555'),
      );
    });

    test('refused loopback falls back to wifi', () async {
      final session = _FakeSession();
      final result = await connect(
        probes: {'127.0.0.1': (result: TcpProbe.refused, errno: 111)},
        handshakes: {'192.168.8.200': session},
      );
      expect(result, same(session));
      expect(handshaken, ['192.168.8.200']);
      final messages = records.map((r) => r.message).toList();
      expect(messages, [
        'adb connect candidates port=5555 wifi=1',
        'adb tcp probe via=loopback port=5555 result=refused errno=111',
        'adb tcp probe via=wifi port=5555 result=ok',
        'adb connected via=wifi port=5555',
      ]);
      expect(messages.any((m) => m.contains('192.168.')), isFalse);
    });

    test('handshake failure on loopback falls back to wifi', () async {
      final session = _FakeSession();
      final result = await connect(handshakes: {'192.168.8.200': session});
      expect(result, same(session));
      expect(handshaken, ['127.0.0.1', '192.168.8.200']);
      expect(
        records.map((r) => r.message),
        contains('adb handshake failed via=loopback port=5555'),
      );
    });

    test('handshake timeout moves on to the next host', () async {
      final session = _FakeSession();
      final result = await connect(
        handshakes: {
          '127.0.0.1': TimeoutException('handshake'),
          '192.168.8.200': session,
        },
      );
      expect(result, same(session));
      expect(handshaken, ['127.0.0.1', '192.168.8.200']);
      final failures = records
          .map((r) => r.message)
          .where((m) => m.contains('via=loopback') && m.contains('handshake'));
      expect(failures, ['adb handshake error via=loopback port=5555']);
    });

    test('stops before the next host once aborted', () async {
      var aborted = false;
      final result = await connect(
        probes: {'127.0.0.1': (result: TcpProbe.refused, errno: 111)},
        isAborted: () {
          final now = aborted;
          aborted = true;
          return now;
        },
      );
      expect(result, isNull);
      expect(probed, ['127.0.0.1']);
    });

    test('tries every wifi address in order', () async {
      final session = _FakeSession();
      final result = await connect(
        wifi: ['192.168.8.200', '192.168.43.1'],
        handshakes: {'192.168.43.1': session},
      );
      expect(result, same(session));
      expect(handshaken, ['127.0.0.1', '192.168.8.200', '192.168.43.1']);
    });

    test(
      'falls back to loopback only when listing interfaces throws',
      () async {
        final result = await connect(wifiThrows: true);
        expect(result, isNull);
        expect(probed, ['127.0.0.1']);
      },
    );

    test('returns null when every host fails', () async {
      final result = await connect(
        probes: {
          '127.0.0.1': (result: TcpProbe.timeout, errno: null),
          '192.168.8.200': (result: TcpProbe.refused, errno: 13),
        },
      );
      expect(result, isNull);
      expect(handshaken, isEmpty);
    });
  });

  test('pickWifiIpv4 keeps only non link-local wlan IPv4 addresses', () {
    final picked = pickWifiIpv4([
      _FakeInterface('wlan0', ['192.168.8.200', '169.254.1.2']),
      _FakeInterface('rmnet0', ['10.1.2.3']),
      _FakeInterface('tun0', ['10.8.0.2']),
      _FakeInterface('wlan1', ['192.168.43.1']),
    ]);
    expect(picked, ['192.168.8.200', '192.168.43.1']);
  });

  group('handshakeWith', () {
    test('disconnects and returns null when the handshake fails', () async {
      final connection = _HandshakeConnection(() async => false);
      expect(await handshakeWith(connection), isNull);
      expect(connection.disconnected, isTrue);
    });

    test('disconnects and rethrows when the handshake throws', () async {
      final connection = _HandshakeConnection(
        () async => throw const SocketException('Connection reset'),
      );
      await expectLater(
        handshakeWith(connection),
        throwsA(isA<SocketException>()),
      );
      expect(connection.disconnected, isTrue);
    });
  });

  group('probeTcp', () {
    test('reports timeout when connecting times out', () async {
      final result = await IOOverrides.runZoned(
        () => probeTcp('127.0.0.1', 5555),
        socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) =>
            throw const SocketException('Connection timed out'),
      );
      expect(result, (result: TcpProbe.timeout, errno: null));
    });

    test('reports ok when something listens', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((socket) => socket.destroy());
      expect((await probeTcp('127.0.0.1', server.port)).result, TcpProbe.ok);
    });

    test('reports refused when nothing listens', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      await server.close();
      // Windows 對沒人聽的本機連接埠會重送約 2 秒才回拒絕，逾時放寬到 5 秒。
      expect(
        (await probeTcp(
          '127.0.0.1',
          port,
          timeout: const Duration(seconds: 5),
        )).result,
        TcpProbe.refused,
      );
    });
  });
}

/// 握手結果由 [_connect] 決定、記錄有沒有中斷的連線替身。
class _HandshakeConnection implements AdbConnection {
  /// 建立替身。
  _HandshakeConnection(this._connect);

  /// 握手的結果。
  final Future<bool> Function() _connect;

  /// 是否呼叫過中斷連線。
  bool disconnected = false;

  @override
  Future<bool> connect() => _connect();

  @override
  Future<bool> disconnect() async => disconnected = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 不做任何事的連線替身。
class _FakeSession implements AdbSession {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 指定名稱與位址的網路介面替身。
class _FakeInterface implements NetworkInterface {
  /// 建立替身。
  _FakeInterface(this.name, List<String> addresses)
    : addresses = addresses.map(_FakeAddress.new).toList();

  @override
  final String name;

  @override
  final List<InterfaceAddress> addresses;

  @override
  int get index => 0;
}

/// 介面位址替身：位址相關屬性轉給真正的 [InternetAddress]。
class _FakeAddress implements InterfaceAddress {
  /// 建立替身。
  _FakeAddress(String address) : _inner = InternetAddress(address);

  /// 實際的位址。
  final InternetAddress _inner;

  @override
  String get address => _inner.address;

  @override
  InternetAddressType get type => _inner.type;

  @override
  bool get isLinkLocal => _inner.isLinkLocal;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 模擬 socket 寫入失敗的例外。
class SocketExceptionStub implements Exception {
  /// 建立例外。
  const SocketExceptionStub();
}
