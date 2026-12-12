import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/sister_apps.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final genshin = kGameVersions.firstWhere(
    (v) => v.id == GameVersionId.genshin,
  );
  const exe = 'genshin_impact_wish_gacha_analyzer.exe';

  group('windows', () {
    late List<String> checked;
    late List<String> started;

    /// 建立 Windows 版 [SisterApps]：登錄檔回 [location] 與 [version]、[exists] 決定 exe 是否存在。
    SisterApps windows({
      String? location,
      String? version,
      bool exists = true,
      Object? startError,
    }) {
      checked = [];
      started = [];
      return SisterApps(
        isAndroid: false,
        readInstallLocation: (appId) =>
            appId == genshin.windowsAppId ? location : null,
        readInstallVersion: (appId) =>
            appId == genshin.windowsAppId ? version : null,
        fileExists: (path) {
          checked.add(path);
          return exists;
        },
        startDetached: (path) async {
          if (startError != null) throw startError;
          started.add(path);
        },
      );
    }

    test('installed with the registry version when the exe exists', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\', version: '1.9.0');
      final status = await apps.installStatus(genshin);
      expect(status.installed, isTrue);
      expect(status.version, '1.9.0');
      expect(checked, ['C:\\Apps\\Genshin\\$exe']);
    });

    test('installed without version when registry has none', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\');
      final status = await apps.installStatus(genshin);
      expect(status.installed, isTrue);
      expect(status.version, isNull);
    });

    test('location without trailing backslash still joins', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin');
      expect((await apps.installStatus(genshin)).installed, isTrue);
      expect(checked, ['C:\\Apps\\Genshin\\$exe']);
    });

    test('not installed when exe is missing', () async {
      final apps = windows(
        location: 'C:\\Apps\\Genshin\\',
        version: '1.9.0',
        exists: false,
      );
      final status = await apps.installStatus(genshin);
      expect(status.installed, isFalse);
      expect(status.version, isNull);
    });

    test('not installed when registry has no entry', () async {
      final apps = windows();
      expect((await apps.installStatus(genshin)).installed, isFalse);
      expect(checked, isEmpty);
    });

    test('open starts the exe detached and returns true', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\');
      expect(await apps.open(genshin), isTrue);
      expect(started, ['C:\\Apps\\Genshin\\$exe']);
    });

    test('open returns false when not installed and starts nothing', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\', exists: false);
      expect(await apps.open(genshin), isFalse);
      expect(started, isEmpty);
    });

    test('open returns false when starting throws', () async {
      final apps = windows(
        location: 'C:\\Apps\\Genshin\\',
        startError: const ProcessException(exe, []),
      );
      expect(await apps.open(genshin), isFalse);
    });
  });

  group('android', () {
    const channel = MethodChannel(SisterApps.channelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> calls;

    /// 讓 Kotlin 端以 [handler] 回應。
    void respond(Object? Function(MethodCall call) handler) {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return handler(call);
      });
    }

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test(
      'asks the channel with the play package and reads the version',
      () async {
        respond((_) => {'installed': true, 'version': '1.9.1-rc.8'});
        final status = await SisterApps(isAndroid: true).installStatus(genshin);
        expect(status.installed, isTrue);
        expect(status.version, '1.9.1-rc.8');
        expect(calls.single.method, 'installStatus');
        expect(calls.single.arguments, {'package': 'tw.reh.genshin.gacha'});
      },
    );

    test('installed without version name', () async {
      respond((_) => {'installed': true, 'version': null});
      final status = await SisterApps(isAndroid: true).installStatus(genshin);
      expect(status.installed, isTrue);
      expect(status.version, isNull);
    });

    test('not installed from the channel', () async {
      respond((_) => {'installed': false});
      final status = await SisterApps(isAndroid: true).installStatus(genshin);
      expect(status.installed, isFalse);
      expect(status.version, isNull);
    });

    test('channel error counts as not installed', () async {
      respond((_) => throw PlatformException(code: 'boom'));
      final status = await SisterApps(isAndroid: true).installStatus(genshin);
      expect(status.installed, isFalse);
    });

    test('open calls launch with the play package', () async {
      respond((_) => true);
      expect(await SisterApps(isAndroid: true).open(genshin), isTrue);
      expect(calls.single.method, 'launch');
      expect(calls.single.arguments, {'package': 'tw.reh.genshin.gacha'});
    });
  });
}
