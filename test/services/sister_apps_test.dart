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

    /// 建立 Windows 版 [SisterApps]：登錄檔回 [location]、[exists] 決定 exe 是否存在。
    SisterApps windows({
      String? location,
      bool exists = true,
      Object? startError,
    }) {
      checked = [];
      started = [];
      return SisterApps(
        isAndroid: false,
        readInstallLocation: (appId) =>
            appId == genshin.windowsAppId ? location : null,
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

    test('installed when registry has location and exe exists', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\');
      expect(await apps.isInstalled(genshin), isTrue);
      expect(checked, ['C:\\Apps\\Genshin\\$exe']);
    });

    test('location without trailing backslash still joins', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin');
      expect(await apps.isInstalled(genshin), isTrue);
      expect(checked, ['C:\\Apps\\Genshin\\$exe']);
    });

    test('not installed when exe is missing', () async {
      final apps = windows(location: 'C:\\Apps\\Genshin\\', exists: false);
      expect(await apps.isInstalled(genshin), isFalse);
    });

    test('not installed when registry has no entry', () async {
      final apps = windows();
      expect(await apps.isInstalled(genshin), isFalse);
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

    test('asks the channel with the play package', () async {
      respond((_) => true);
      expect(await SisterApps(isAndroid: true).isInstalled(genshin), isTrue);
      expect(calls.single.method, 'isInstalled');
      expect(calls.single.arguments, {'package': 'tw.reh.genshin.gacha'});
    });

    test('channel error counts as not installed', () async {
      respond((_) => throw PlatformException(code: 'boom'));
      expect(await SisterApps(isAndroid: true).isInstalled(genshin), isFalse);
    });

    test('open calls launch with the play package', () async {
      respond((_) => true);
      expect(await SisterApps(isAndroid: true).open(genshin), isTrue);
      expect(calls.single.method, 'launch');
      expect(calls.single.arguments, {'package': 'tw.reh.genshin.gacha'});
    });
  });
}
