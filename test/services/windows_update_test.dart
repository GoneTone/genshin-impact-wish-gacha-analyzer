import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/windows_update.dart';

void main() {
  late Directory dir;
  final body = List<int>.generate(307200, (i) => i % 251);
  final bodyDigest = sha256.convert(body).toString();

  setUp(() => dir = Directory.systemTemp.createTempSync('windows_update_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// 建立指向測試網址的安裝檔資產。
  InstallerAsset asset({String? digest, String scheme = 'https'}) =>
      InstallerAsset(
        name: 'Setup-1.2.0.exe',
        url: Uri.parse('$scheme://example.com/Setup-1.2.0.exe'),
        size: body.length,
        sha256: digest,
      );

  /// 以 64 KB 分段串流 [bytes] 的 client；[contentLength] 為 null 代表不給長度。
  MockClient streamingClient(
    List<int> bytes, {
    int? contentLength,
    int status = 200,
    bool failMidway = false,
  }) => MockClient.streaming((request, _) async {
    Stream<List<int>> chunks() async* {
      for (var i = 0; i < bytes.length; i += 65536) {
        if (failMidway && i > 0) throw http.ClientException('connection reset');
        yield bytes.sublist(i, (i + 65536).clamp(0, bytes.length));
      }
    }

    return http.StreamedResponse(
      chunks(),
      status,
      contentLength: contentLength,
    );
  });

  /// [dir] 內的檔名清單。
  List<String> files() => dir
      .listSync()
      .map((e) => e.path.split(Platform.pathSeparator).last)
      .toList();

  test(
    'downloads to .part, verifies sha256, renames and reports progress',
    () async {
      final progress = <({int bytes, int total})>[];
      final file = await downloadInstaller(
        client: streamingClient(body, contentLength: body.length),
        asset: asset(digest: bodyDigest),
        dir: dir,
        onProgress: progress.add,
      );
      expect(file.path, endsWith('Setup-1.2.0.exe'));
      expect(file.readAsBytesSync(), body);
      expect(progress.last, (bytes: 307200, total: 307200));
      expect(files(), ['Setup-1.2.0.exe']);
    },
  );

  test(
    'digest mismatch deletes the partial file and throws InstallerDigestMismatch',
    () async {
      await expectLater(
        downloadInstaller(
          client: streamingClient(body, contentLength: body.length),
          asset: asset(digest: 'a' * 64),
          dir: dir,
          onProgress: (_) {},
        ),
        throwsA(isA<InstallerDigestMismatch>()),
      );
      expect(files(), isEmpty);
    },
  );

  test(
    'stream error mid-way deletes the partial file and throws InstallerDownloadNetwork',
    () async {
      await expectLater(
        downloadInstaller(
          client: streamingClient(body, failMidway: true),
          asset: asset(digest: bodyDigest),
          dir: dir,
          onProgress: (_) {},
        ),
        throwsA(isA<InstallerDownloadNetwork>()),
      );
      expect(files(), isEmpty);
    },
  );

  test(
    'stalled stream times out, deletes the partial file and throws InstallerDownloadNetwork',
    () async {
      final stalled = StreamController<List<int>>();
      addTearDown(stalled.close);
      stalled.add([1, 2, 3]);
      await expectLater(
        downloadInstaller(
          client: MockClient.streaming(
            (_, _) async => http.StreamedResponse(stalled.stream, 200),
          ),
          asset: asset(digest: bodyDigest),
          dir: dir,
          onProgress: (_) {},
          inactivityTimeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<InstallerDownloadNetwork>()),
      );
      expect(files(), isEmpty);
    },
  );

  test(
    'non-200 throws InstallerDownloadHttp(status) and leaves no file',
    () async {
      await expectLater(
        downloadInstaller(
          client: streamingClient([1, 2, 3], status: 404),
          asset: asset(digest: bodyDigest),
          dir: dir,
          onProgress: (_) {},
        ),
        throwsA(
          isA<InstallerDownloadHttp>().having((e) => e.status, 'status', 404),
        ),
      );
      expect(files(), isEmpty);
    },
  );

  test(
    'missing digest throws InstallerDigestMissing without any request',
    () async {
      var requests = 0;
      await expectLater(
        downloadInstaller(
          client: MockClient((_) async {
            requests++;
            return http.Response('', 200);
          }),
          asset: asset(),
          dir: dir,
          onProgress: (_) {},
        ),
        throwsA(isA<InstallerDigestMissing>()),
      );
      expect(requests, 0);
    },
  );

  test(
    'non-https url throws InstallerDownloadInsecureUrl without any request',
    () async {
      var requests = 0;
      await expectLater(
        downloadInstaller(
          client: MockClient((_) async {
            requests++;
            return http.Response('', 200);
          }),
          asset: asset(digest: bodyDigest, scheme: 'http'),
          dir: dir,
          onProgress: (_) {},
        ),
        throwsA(isA<InstallerDownloadInsecureUrl>()),
      );
      expect(requests, 0);
      expect(files(), isEmpty);
    },
  );

  test('unknown content length reports total 0', () async {
    final progress = <({int bytes, int total})>[];
    await downloadInstaller(
      client: streamingClient(body),
      asset: asset(digest: bodyDigest),
      dir: dir,
      onProgress: progress.add,
    );
    expect(progress, isNotEmpty);
    expect(progress.every((p) => p.total == 0), isTrue);
    expect(progress.last.bytes, body.length);
  });

  test('installerMatches is false for a tampered or missing file', () async {
    final file = File('${dir.path}${Platform.pathSeparator}Setup.exe')
      ..writeAsBytesSync(body);
    expect(await installerMatches(file, bodyDigest), isTrue);
    file.writeAsBytesSync([0], mode: FileMode.append);
    expect(await installerMatches(file, bodyDigest), isFalse);
    file.deleteSync();
    expect(await installerMatches(file, bodyDigest), isFalse);
  });

  test('launcher script quotes paths with spaces, CJK and apostrophes', () {
    final script = buildLauncherScript(
      installerPath:
          r"C:\Users\O'Brien 王\AppData\Local\tw.reh\x\update\Setup-1.2.0.exe",
      logPath: r"C:\Users\O'Brien 王\AppData\Local\tw.reh\x\update\install.log",
      launcherLogPath:
          r"C:\Users\O'Brien 王\AppData\Local\tw.reh\x\update\launcher.log",
      appExePath: r"C:\Program Files\App’s\app.exe",
    );
    expect(script, contains(r"-FilePath 'C:\Users\O''Brien 王\"));
    expect(script, contains(r"""'/LOG="C:\Users\O''Brien 王\"""));
    expect(script, contains("'/NORESTARTAPPLICATIONS'"));
    expect(script, contains("'/NOCANCEL'"));
    expect(script, isNot(contains('/LANG')));
    // 智慧引號在 PowerShell 也是單引號分隔符，同樣要成對。
    expect(script, contains(r"-FilePath 'C:\Program Files\App’’s\app.exe'"));
  });

  test(
    'launcher script records Start-Process failures to launcher.log and still relaunches',
    () {
      final script = buildLauncherScript(
        installerPath: r'C:\u\Setup.exe',
        logPath: r'C:\u\install.log',
        launcherLogPath: r"C:\u\O'Brien\launcher.log",
        appExePath: r'C:\app\app.exe',
      );
      final lines = script.split('\n');
      expect(lines, hasLength(2));
      // 安裝與重開各自 try/catch：UAC 按「否」讓安裝失敗時仍要把 App 開回來。
      for (final line in lines) {
        expect(line, startsWith('try { Start-Process -FilePath '));
        expect(line, contains('-ErrorAction Stop } catch { '));
        expect(
          line,
          contains(
            r"Add-Content -LiteralPath 'C:\u\O''Brien\launcher.log' -Encoding UTF8",
          ),
        );
      }
      expect(lines.first, contains('-Wait -ErrorAction Stop'));
      expect(lines.last, contains(r"-FilePath 'C:\app\app.exe'"));
      // 只有 /LOG 的值用雙引號，其餘一律單引號，避免命令列層層引號解析。
      expect(
        script.replaceFirst(r'/LOG="C:\u\install.log"', ''),
        isNot(contains('"')),
      );
    },
  );

  test(
    'startLauncher starts hidden powershell directly by full System32 path without cmd',
    () async {
      late String executable;
      late String arguments;
      late String cwd;
      await startLauncher(
        'SCRIPT',
        launch: (exe, args, workingDirectory) {
          executable = exe;
          arguments = args;
          cwd = workingDirectory;
        },
      );
      // 用完整路徑並以 System32 為工作目錄，避免工作目錄內的同名 exe 劫持。
      expect(cwd, endsWith(r'\System32'));
      expect(executable, '$cwd\\WindowsPowerShell\\v1.0\\powershell.exe');
      expect(executable, isNot(contains('cmd.exe')));
      // 'SCRIPT' 以 UTF-16LE 編碼後的 base64。
      expect(
        arguments,
        '-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand '
        'UwBDAFIASQBQAFQA',
      );
    },
  );
}
