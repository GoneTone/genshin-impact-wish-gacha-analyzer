import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/windows_installer.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/play_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/app_release.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';

/// 不做 bootstrap 與 I/O、更新進度固定為 [initial] 的 repository 替身。
class _Repo extends GachaRepository {
  /// 建立替身；[initial] 非 null 代表有進行中的祈願紀錄更新。
  _Repo([this.initial]);

  /// 初始的更新進度。
  final UpdateProgress? initial;

  @override
  GachaState build() => GachaState(progress: initial, isBootstrapping: false);
}

/// 只記錄 flush 呼叫的 [LogService] 替身。
class _FlushLog extends Fake implements LogService {
  /// 建立替身；每次 flush 都呼叫 [onFlush]。
  _FlushLog(this.onFlush);

  /// flush 時的回呼。
  final void Function() onFlush;

  @override
  Future<void> flush() async => onFlush();
}

/// 測試用的安裝位置（與 Inno 寫入登錄檔相同，帶結尾 `\`）。
const _location = r'C:\Program Files\Genshin_Impact_Wish_Gacha_Analyzer\';

/// 收集 [Logger.root] 的記錄訊息，測試結束自動取消監聽。
List<String> _collectLogs() {
  final logs = <String>[];
  final sub = Logger.root.onRecord.listen(
    (r) => logs.add('${r.level.name} ${r.message}'),
  );
  addTearDown(sub.cancel);
  return logs;
}

void main() {
  Logger.root.level = Level.ALL;

  late Directory dir;
  final body = List<int>.generate(200000, (i) => i % 251);
  final digest = sha256.convert(body).toString();

  setUp(() => dir = Directory.systemTemp.createTempSync('windows_update_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// 版本 [version] 的 release；[asset] 為 false 時不附安裝檔。
  AppRelease release(String version, {String? sha, bool asset = true}) {
    final name = WindowsInstaller.fileName(version);
    return AppRelease(
      tagName: 'v$version',
      version: version,
      name: 'v$version',
      body: '',
      htmlUrl: 'https://example.com/v$version',
      publishedAt: DateTime.utc(2026, 12),
      installer: asset
          ? InstallerAsset(
              name: name,
              url: Uri.parse('https://example.com/$name'),
              size: body.length,
              sha256: sha,
            )
          : null,
    );
  }

  /// [dir] 內版本 [version] 的安裝檔。
  File installer(String version) => File(
    '${dir.path}${Platform.pathSeparator}${WindowsInstaller.fileName(version)}',
  );

  /// [dir] 內的檔名清單。
  List<String> files() => dir
      .listSync()
      .map((e) => e.path.split(Platform.pathSeparator).last)
      .toList();

  /// 依序記錄啟動程式與結束 App 的呼叫。
  late List<String> calls;

  /// 建立 Windows 更新所需的容器。
  ProviderContainer container({
    http.Client? client,
    String? location = _location,
    bool releaseMode = true,
    bool android = false,
    UpdateProgress? gachaProgress,
    void Function()? onLocationRead,
    Future<void> Function()? exit,
    List<Override> extra = const [],
  }) {
    calls = [];
    final c = ProviderContainer(
      overrides: [
        updateDirProvider.overrideWith((ref) async => dir),
        httpClientProvider.overrideWithValue(
          client ?? MockClient((_) async => http.Response('', 500)),
        ),
        installLocationProvider.overrideWithValue(() {
          onLocationRead?.call();
          return location;
        }),
        isReleaseModeProvider.overrideWithValue(releaseMode),
        launcherStarterProvider.overrideWithValue(
          (script) async => calls.add('launch:$script'),
        ),
        appExitProvider.overrideWithValue(
          exit ?? () async => calls.add('exit'),
        ),
        gachaRepositoryProvider.overrideWith(() => _Repo(gachaProgress)),
        isAndroidProvider.overrideWithValue(android),
        ...extra,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    'start downloads and ends downloaded; second start while downloading is ignored',
    () async {
      var requests = 0;
      final c = container(
        client: MockClient.streaming((_, _) async {
          requests++;
          return http.StreamedResponse(
            Stream.value(body),
            200,
            contentLength: body.length,
          );
        }),
      );
      final seen = <UpdateDownloadProgress?>[];
      c.listen(windowsUpdateProgressProvider, (_, p) => seen.add(p));
      final n = c.read(windowsUpdateProvider.notifier);
      final r = release('1.13.0', sha: digest);
      await Future.wait([n.start(r), n.start(r)]);
      expect(requests, 1);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
      expect(installer('1.13.0').readAsBytesSync(), body);
      expect(seen, contains((bytes: body.length, total: body.length)));
      expect(c.read(windowsUpdateProgressProvider), isNull);
    },
  );

  test(
    'start without digest goes straight to failed with no request',
    () async {
      var requests = 0;
      final c = container(
        client: MockClient((_) async {
          requests++;
          return http.Response('', 200);
        }),
      );
      final n = c.read(windowsUpdateProvider.notifier);
      await n.start(release('1.13.0'));
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
      await n.start(release('1.13.0', asset: false));
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
      expect(requests, 0);
    },
  );

  test('a failed download ends failed and clears the progress', () async {
    final c = container(
      client: MockClient.streaming(
        (_, _) async => http.StreamedResponse(Stream.value(body), 404),
      ),
    );
    await c
        .read(windowsUpdateProvider.notifier)
        .start(release('1.13.0', sha: digest));
    expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
    expect(c.read(windowsUpdateProgressProvider), isNull);
  });

  group('tag', () {
    /// 回傳完整安裝檔的下載替身。
    MockClient ok() => MockClient.streaming(
      (_, _) async => http.StreamedResponse(
        Stream.value(body),
        200,
        contentLength: body.length,
      ),
    );

    /// 記錄每次階段變化時的 (階段, tag)。
    List<(UpdateDownloadPhase, String?)> track(ProviderContainer c) {
      final n = c.read(windowsUpdateProvider.notifier);
      final seen = <(UpdateDownloadPhase, String?)>[];
      c.listen(windowsUpdateProvider, (_, p) => seen.add((p, n.tag)));
      return seen;
    }

    test('follows the release from download to supersede', () async {
      final c = container(client: ok());
      final seen = track(c);
      final n = c.read(windowsUpdateProvider.notifier);
      expect(n.tag, isNull);
      await n.start(release('1.13.0', sha: digest));
      await n.cleanup(keep: release('1.14.0', sha: digest));
      expect(seen, [
        (UpdateDownloadPhase.downloading, 'v1.13.0'),
        (UpdateDownloadPhase.downloaded, 'v1.13.0'),
        (UpdateDownloadPhase.idle, null),
      ]);
    });

    test('is cleared when the download fails', () async {
      final c = container(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(Stream.value(body), 404),
        ),
      );
      final seen = track(c);
      final n = c.read(windowsUpdateProvider.notifier);
      await n.start(release('1.13.0', sha: digest));
      expect(seen.first, (UpdateDownloadPhase.downloading, 'v1.13.0'));
      expect(n.tag, isNull);
    });

    test('is set by adoptExisting', () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final seen = track(c);
      await c
          .read(windowsUpdateProvider.notifier)
          .adoptExisting(release('1.13.0', sha: digest));
      expect(seen, [(UpdateDownloadPhase.downloaded, 'v1.13.0')]);
    });

    test('a new download after a failed install shows the new tag', () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container(client: ok(), location: null);
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      await n.install();
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
      final seen = track(c);
      await n.start(release('1.14.0', sha: digest));
      expect(seen.first, (UpdateDownloadPhase.downloading, 'v1.14.0'));
    });
  });

  test(
    'adoptExisting picks up a verified file and logs the previous install.log',
    () async {
      final logs = _collectLogs();
      installer('1.13.0').writeAsBytesSync(body);
      final log = File('${dir.path}${Platform.pathSeparator}install.log')
        ..writeAsStringSync(
          List.generate(25, (i) => 'line ${i + 1}').join('\r\n'),
        );
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      expect(await n.adoptExisting(release('1.13.0', sha: digest)), isTrue);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
      expect(log.existsSync(), isFalse);
      final warning = logs.singleWhere(
        (l) => l.startsWith('WARNING previous install did not complete'),
      );
      expect(warning, contains('line 6'));
      expect(warning, contains('line 25'));
      expect(warning, isNot(contains('line 5')));

      // 已是 downloaded 時不重新驗證，直接回 true。
      installer('1.13.0').deleteSync();
      expect(await n.adoptExisting(release('1.13.0', sha: digest)), isTrue);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
    },
  );

  group('launcher.log from a failed launcher is reported once and deleted', () {
    /// 寫入 PowerShell 5.1 `Add-Content -Encoding UTF8` 風格（帶 BOM）的 launcher.log。
    File seedLauncherLog() =>
        File('${dir.path}${Platform.pathSeparator}launcher.log')
          ..writeAsStringSync('\uFEFFinstaller start failed: canceled\r\n');

    /// 收到的 launcher.log 警告。
    List<String> launcherWarnings(List<String> logs) => logs
        .where((l) => l.startsWith('WARNING previous install launcher failed'))
        .toList();

    test('by cleanup alone (already up to date)', () async {
      final logs = _collectLogs();
      final log = seedLauncherLog();
      await container().read(windowsUpdateProvider.notifier).cleanup();
      expect(log.existsSync(), isFalse);
      final warning = launcherWarnings(logs).single;
      expect(warning, contains('installer start failed: canceled'));
      expect(warning, isNot(contains('\uFEFF')));
    });

    test('by adopt then cleanup, as on startup', () async {
      final logs = _collectLogs();
      installer('1.13.0').writeAsBytesSync(body);
      final log = seedLauncherLog();
      final n = container().read(windowsUpdateProvider.notifier);
      final r = release('1.13.0', sha: digest);
      expect(await n.adoptExisting(r), isTrue);
      await n.cleanup(keep: r);
      expect(log.existsSync(), isFalse);
      expect(launcherWarnings(logs), hasLength(1));
    });

    test('even when the installer is gone', () async {
      final logs = _collectLogs();
      final log = seedLauncherLog();
      final n = container().read(windowsUpdateProvider.notifier);
      final r = release('1.13.0', sha: digest);
      expect(await n.adoptExisting(r), isFalse);
      await n.cleanup(keep: r);
      expect(log.existsSync(), isFalse);
      expect(launcherWarnings(logs), hasLength(1));
    });
  });

  test('adoptExisting ignores a tampered file', () async {
    installer('1.13.0').writeAsBytesSync([...body, 0]);
    final c = container();
    final n = c.read(windowsUpdateProvider.notifier);
    expect(await n.adoptExisting(release('1.13.0', sha: digest)), isFalse);
    expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.idle);
    expect(await n.adoptExisting(release('1.14.0', sha: digest)), isFalse);
  });

  test(
    'cleanup keeps only the latest installer and removes .part, old versions and install.log',
    () async {
      void seed() {
        installer('1.12.0').writeAsBytesSync([1]);
        File('${installer('1.13.0').path}.part').writeAsBytesSync([2]);
        File(
          '${dir.path}${Platform.pathSeparator}install.log',
        ).writeAsStringSync('log');
      }

      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      seed();
      await n.cleanup(keep: release('1.13.0', sha: digest));
      expect(files(), isEmpty);

      seed();
      installer('1.13.0').writeAsBytesSync(body);
      await n.cleanup(keep: release('1.13.0', sha: digest));
      expect(files(), [WindowsInstaller.fileName('1.13.0')]);

      await n.cleanup();
      expect(files(), isEmpty);
    },
  );

  test(
    'adoptExisting backs off when a download starts while it verifies',
    () async {
      installer('1.13.0').writeAsBytesSync(body);
      final gate = Completer<void>();
      final c = container(
        client: MockClient.streaming((_, _) async {
          await gate.future;
          return http.StreamedResponse(
            Stream.value(body),
            200,
            contentLength: body.length,
          );
        }),
      );
      final n = c.read(windowsUpdateProvider.notifier);
      final r = release('1.13.0', sha: digest);
      final adopted = n.adoptExisting(r);
      final download = n.start(r);
      expect(await adopted, isFalse);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloading);
      gate.complete();
      await download;
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
    },
  );

  test(
    'cleanup leaves the installer alone while it is being installed',
    () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      await n.install();
      expect(calls.last, 'exit');
      await n.cleanup();
      expect(installer('1.13.0').existsSync(), isTrue);
    },
  );

  test('cleanup tolerates a missing update directory', () async {
    dir.deleteSync(recursive: true);
    addTearDown(dir.createSync);
    final c = container();
    await c.read(windowsUpdateProvider.notifier).cleanup();
  });

  test(
    'install re-verifies, starts the launcher once with the install-location exe, then exits',
    () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      await Future.wait([n.install(), n.install()]);
      expect(calls, hasLength(2));
      expect(
        calls.first,
        contains(
          r"-FilePath 'C:\Program Files\Genshin_Impact_Wish_Gacha_Analyzer\genshin_impact_wish_gacha_analyzer.exe'",
        ),
      );
      expect(calls.first, contains("-FilePath '${installer('1.13.0').path}'"));
      expect(
        calls.first,
        contains('/LOG="${dir.path}${Platform.pathSeparator}install.log"'),
      );
      expect(
        calls.first,
        contains("'${dir.path}${Platform.pathSeparator}launcher.log'"),
      );
      expect(calls.last, 'exit');
      await n.install();
      expect(calls, hasLength(2));
    },
  );

  test(
    'install with a tampered file deletes it, fails, and never starts the launcher',
    () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      installer('1.13.0').writeAsBytesSync([0], mode: FileMode.append);
      await n.install();
      expect(calls, isEmpty);
      expect(installer('1.13.0').existsSync(), isFalse);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
    },
  );

  test(
    'install logs whether the installer still exists when re-verification fails',
    () async {
      final logs = _collectLogs();
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      installer('1.13.0').deleteSync();
      await n.install();
      expect(calls, isEmpty);
      expect(
        logs,
        contains(
          'WARNING installer re-verification failed before install '
          'tag=v1.13.0 exists=false',
        ),
      );
    },
  );

  test(
    'a failing app exit after the launcher started is logged and blocks a second launch',
    () async {
      final logs = _collectLogs();
      installer('1.13.0').writeAsBytesSync(body);
      final c = container(exit: () async => throw StateError('exit refused'));
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.13.0', sha: digest));
      await n.install();
      expect(calls, hasLength(1));
      expect(
        logs,
        contains('WARNING app exit after launcher failed tag=v1.13.0'),
      );
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
      await n.install();
      expect(calls, hasLength(1));
    },
  );

  test(
    'a newer release supersedes the installer downloaded in this session',
    () async {
      installer('1.2.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      expect(await n.adoptExisting(release('1.2.0', sha: digest)), isTrue);
      await n.cleanup(keep: release('1.3.0', sha: digest));
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.idle);
      expect(installer('1.2.0').existsSync(), isFalse);
      await n.install();
      expect(calls, isEmpty);
    },
  );

  test(
    'adoptExisting for a newer version drops the old download and adopts the new file',
    () async {
      installer('1.2.0').writeAsBytesSync(body);
      installer('1.3.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.adoptExisting(release('1.2.0', sha: digest));
      expect(await n.adoptExisting(release('1.3.0', sha: digest)), isTrue);
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
      await n.install();
      expect(calls.first, contains("-FilePath '${installer('1.3.0').path}'"));
    },
  );

  test(
    'every failed start notifies listeners, even when already failed',
    () async {
      final c = container();
      final seen = <UpdateDownloadPhase>[];
      c.listen(windowsUpdateProvider, (_, p) => seen.add(p));
      final n = c.read(windowsUpdateProvider.notifier);
      await n.start(release('1.3.0'));
      await n.start(release('1.3.0'));
      expect(seen, [UpdateDownloadPhase.failed, UpdateDownloadPhase.failed]);
    },
  );

  test(
    'dismissFailure turns failed into idle and leaves other phases',
    () async {
      installer('1.13.0').writeAsBytesSync(body);
      final c = container();
      final n = c.read(windowsUpdateProvider.notifier);
      await n.start(release('1.3.0'));
      n.dismissFailure();
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.idle);
      await n.start(release('1.3.0'));
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
      await n.adoptExisting(release('1.13.0', sha: digest));
      n.dismissFailure();
      expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
    },
  );

  test('install without an install location fails without launching', () async {
    installer('1.13.0').writeAsBytesSync(body);
    final c = container(location: null);
    final n = c.read(windowsUpdateProvider.notifier);
    await n.adoptExisting(release('1.13.0', sha: digest));
    await n.install();
    expect(calls, isEmpty);
    expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.failed);
  });

  test('install does nothing while a gacha update is in progress', () async {
    installer('1.13.0').writeAsBytesSync(body);
    final c = container(gachaProgress: const Preparing());
    final n = c.read(windowsUpdateProvider.notifier);
    await n.adoptExisting(release('1.13.0', sha: digest));
    await n.install();
    expect(calls, isEmpty);
    expect(c.read(windowsUpdateProvider), UpdateDownloadPhase.downloaded);
    expect(installer('1.13.0').existsSync(), isTrue);
  });

  test(
    'updateDownloadPhaseProvider follows Play on Android and Windows notifier otherwise',
    () async {
      for (final android in [true, false]) {
        final progress = StreamController<UpdateDownloadProgress>.broadcast();
        addTearDown(progress.close);
        final c = container(
          android: android,
          extra: [
            playDownloadProgressProvider.overrideWith((ref) => progress.stream),
          ],
        );
        c.listen(updateDownloadProgressProvider, (_, _) {});
        // Windows 下載失敗、Play 維持 idle，兩者可區分。
        await c.read(windowsUpdateProvider.notifier).start(release('1.13.0'));
        c.read(windowsUpdateProgressProvider.notifier).set((
          bytes: 1,
          total: 9,
        ));
        progress.add((bytes: 2, total: 9));
        await Future<void>.delayed(Duration.zero);
        expect(
          c.read(updateDownloadPhaseProvider),
          android ? UpdateDownloadPhase.idle : UpdateDownloadPhase.failed,
          reason: 'android=$android',
        );
        expect(
          c.read(updateDownloadProgressProvider),
          android ? (bytes: 2, total: 9) : (bytes: 1, total: 9),
          reason: 'android=$android',
        );
      }
    },
  );

  test(
    'the Play progress stream is released once nothing shows the progress',
    () async {
      var disposed = false;
      final progress = StreamController<UpdateDownloadProgress>.broadcast();
      addTearDown(progress.close);
      final c = container(
        android: true,
        extra: [
          playDownloadProgressProvider.overrideWith((ref) {
            ref.onDispose(() => disposed = true);
            return progress.stream;
          }),
        ],
      );
      final sub = c.listen(updateDownloadProgressProvider, (_, _) {});
      await c.pump();
      expect(disposed, isFalse);
      sub.close();
      await c.pump();
      expect(disposed, isTrue);
    },
  );

  test('eligible only in release mode with an install location', () {
    expect(container().read(windowsInAppUpdateEligibleProvider), isTrue);
    expect(
      container(location: null).read(windowsInAppUpdateEligibleProvider),
      isFalse,
    );
    var reads = 0;
    expect(
      container(
        releaseMode: false,
        onLocationRead: () => reads++,
      ).read(windowsInAppUpdateEligibleProvider),
      isFalse,
    );
    expect(reads, 0);
  });
  group('appExitProvider default', () {
    /// 依序記錄隱藏視窗與 flush log 的呼叫。
    late List<String> steps;

    /// 測試 binding 收到必須結束的請求時拋的錯誤，代表已走到結束 App 這一步。
    final exitRequested = throwsA(
      isA<FlutterError>().having(
        (e) => e.message,
        'message',
        contains('application exit request'),
      ),
    );

    setUp(() {
      steps = [];
      TestWidgetsFlutterBinding.ensureInitialized();
    });

    /// 只替換隱藏／顯示視窗與 log，保留預設 [appExitProvider] 的容器。
    ProviderContainer exitContainer(
      void Function() hide, {
      void Function()? show,
    }) {
      final c = ProviderContainer(
        overrides: [
          windowHiderProvider.overrideWithValue(hide),
          windowShowerProvider.overrideWithValue(
            show ?? () => steps.add('show'),
          ),
          logServiceProvider.overrideWithValue(
            _FlushLog(() => steps.add('flush')),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('hides the window before flushing the log and exiting', () async {
      await expectLater(
        exitContainer(() => steps.add('hide')).read(appExitProvider)(),
        exitRequested,
      );
      expect(steps, ['hide', 'flush', 'show']);
    });

    test('a failing show after a failed exit is only logged', () async {
      final logs = _collectLogs();
      await expectLater(
        exitContainer(
          () => steps.add('hide'),
          show: () => throw StateError('no window'),
        ).read(appExitProvider)(),
        exitRequested,
      );
      expect(logs, contains('WARNING window show after failed exit failed'));
    });

    test('a failing hide is logged and the app still exits', () async {
      final logs = _collectLogs();
      await expectLater(
        exitContainer(
          () => throw StateError('no window'),
        ).read(appExitProvider)(),
        exitRequested,
      );
      expect(steps, ['flush', 'show']);
      expect(logs, contains('WARNING window hide before exit failed'));
    });
  });
}
