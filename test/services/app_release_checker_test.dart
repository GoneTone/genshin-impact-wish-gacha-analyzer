import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';

http.Response _ok(List<Map<String, dynamic>> body) =>
    http.Response(jsonEncode(body), 200);

Map<String, dynamic> _release({
  required String tag,
  required String published,
  bool prerelease = false,
  bool draft = false,
  String name = '',
  String body = '',
  String htmlUrl = 'https://example.com',
  Object? assets,
}) => {
  'tag_name': tag,
  'name': name,
  'body': body,
  'prerelease': prerelease,
  'draft': draft,
  'html_url': htmlUrl,
  'published_at': published,
  'assets': ?assets,
};

void main() {
  group('fetchNewerReleases — happy path', () {
    test('回傳新到舊的、比 currentVersion 新的 release', () async {
      final client = MockClient(
        (req) async => _ok([
          _release(tag: 'v1.2.0', published: '2026-05-13T00:00:00Z'),
          _release(tag: 'v1.1.0', published: '2026-05-10T00:00:00Z'),
          _release(tag: 'v1.0.0', published: '2026-05-01T00:00:00Z'),
        ]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      );
      expect(result.map((r) => r.tagName), ['v1.2.0', 'v1.1.0']);
      expect(result[0].version, '1.2.0');
      expect(result[0].publishedAt, DateTime.utc(2026, 5, 13));
    });
  });

  group('fetchNewerReleases — filtering', () {
    test('過濾 prerelease 與 draft', () async {
      final client = MockClient(
        (_) async => _ok([
          _release(tag: 'v1.2.0', published: '2026-05-13T00:00:00Z'),
          _release(
            tag: 'v1.3.0',
            published: '2026-05-14T00:00:00Z',
            prerelease: true,
          ),
          _release(
            tag: 'v1.4.0',
            published: '2026-05-15T00:00:00Z',
            draft: true,
          ),
        ]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      );
      expect(result.map((r) => r.tagName), ['v1.2.0']);
    });

    test('tag 格式錯（"weird-tag"）→ 該筆跳過，其他正常', () async {
      final client = MockClient(
        (_) async => _ok([
          _release(tag: 'v1.2.0', published: '2026-05-13T00:00:00Z'),
          _release(tag: 'weird-tag', published: '2026-05-14T00:00:00Z'),
        ]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      );
      expect(result.map((r) => r.tagName), ['v1.2.0']);
    });

    test('current = 最新 → 回空 list', () async {
      final client = MockClient(
        (_) async =>
            _ok([_release(tag: 'v1.0.0', published: '2026-05-13T00:00:00Z')]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      );
      expect(result, isEmpty);
    });

    test('tag 無 "v" 前綴也可被 parse', () async {
      final client = MockClient(
        (_) async =>
            _ok([_release(tag: '1.2.0', published: '2026-05-13T00:00:00Z')]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      );
      expect(result.map((r) => r.tagName), ['1.2.0']);
      expect(result[0].version, '1.2.0');
    });

    test('currentVersion 帶 build metadata → 與相同 SemVer tag 視為相等', () async {
      final client = MockClient(
        (_) async =>
            _ok([_release(tag: 'v1.0.0', published: '2026-05-13T00:00:00Z')]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0+1',
        client: client,
      );
      expect(result, isEmpty);
    });

    test('currentVersion 帶 build metadata → 真正較新的 tag 仍被偵測', () async {
      final client = MockClient(
        (_) async =>
            _ok([_release(tag: 'v1.0.1', published: '2026-05-13T00:00:00Z')]),
      );
      final result = await fetchNewerReleases(
        currentVersion: '1.0.0+1',
        client: client,
      );
      expect(result.map((r) => r.tagName), ['v1.0.1']);
    });
  });

  group('fetchNewerReleases — errors', () {
    test('200 但 body 非 JSON list → ReleaseCheckFormat', () async {
      final client = MockClient(
        (_) async => http.Response(jsonEncode({'oops': 1}), 200),
      );
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('200 但 body 不是 JSON → ReleaseCheckFormat', () async {
      final client = MockClient((_) async => http.Response('<html/>', 200));
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('200 但 body 是非法 UTF-8 → ReleaseCheckFormat', () async {
      final client = MockClient(
        (_) async => http.Response.bytes(
          [0x5b, 0xff, 0xfe, 0x5d],
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await expectLater(
        fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('503 → ReleaseCheckServer(503)', () async {
      final client = MockClient((_) async => http.Response('boom', 503));
      try {
        await fetchNewerReleases(currentVersion: '1.0.0', client: client);
        fail('expected throw');
      } on ReleaseCheckServer catch (e) {
        expect(e.status, 503);
      }
    });

    test('429 → ReleaseCheckRateLimited (secondary rate limit)', () async {
      final client = MockClient(
        (_) async => http.Response('rate limited', 429),
      );
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckRateLimited>()),
      );
    });

    test('403 + x-ratelimit-remaining: 0 → ReleaseCheckRateLimited', () async {
      final client = MockClient(
        (_) async => http.Response(
          'forbidden',
          403,
          headers: const {'x-ratelimit-remaining': '0'},
        ),
      );
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckRateLimited>()),
      );
    });

    test('403 但 ratelimit 還有 → ReleaseCheckServer(403)', () async {
      final client = MockClient(
        (_) async => http.Response(
          'forbidden',
          403,
          headers: const {'x-ratelimit-remaining': '42'},
        ),
      );
      try {
        await fetchNewerReleases(currentVersion: '1.0.0', client: client);
        fail('expected throw');
      } on ReleaseCheckServer catch (e) {
        expect(e.status, 403);
      }
    });

    test('SocketException → ReleaseCheckNetwork', () async {
      final client = MockClient((_) async {
        throw const SocketException('offline');
      });
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckNetwork>()),
      );
    });

    test('http.ClientException → ReleaseCheckNetwork', () async {
      final client = MockClient((_) async {
        throw http.ClientException('connection reset');
      });
      expect(
        () => fetchNewerReleases(currentVersion: '1.0.0', client: client),
        throwsA(isA<ReleaseCheckNetwork>()),
      );
    });

    test('TimeoutException 觸發 → ReleaseCheckTimeout', () {
      // 用 fakeAsync 驅動虛擬時間：production 端 .timeout(10s) 在虛擬時鐘
      // 觸發即可，不必真的等掛鐘 10 秒。先前版本讓 mock 真實 delay 15s 來
      // 逼出 timeout，整條測試實跑 ~10 真實秒、test-level 上限只有 20s，在
      // 並行的 CI runner 上 timer 漂移會撞線造成 flaky；改虛擬時間後確定性
      // 且瞬間完成。
      fakeAsync((async) {
        final client = MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 15));
          return http.Response('[]', 200);
        });

        Object? caught;
        fetchNewerReleases(currentVersion: '1.0.0', client: client).then(
          (_) {},
          onError: (Object e) {
            caught = e;
          },
        );

        // 推進到超過 10s 內部 timeout、但不到 mock 的 15s 回應：.timeout 先觸發。
        async.elapse(const Duration(seconds: 11));

        expect(caught, isA<ReleaseCheckTimeout>());
      });
    });

    test('currentVersion 無法 parse → ReleaseCheckFormat', () async {
      final client = MockClient((_) async => _ok([]));
      expect(
        () =>
            fetchNewerReleases(currentVersion: 'not-a-version', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });
  });

  group('fetchReleaseByVersion — happy path', () {
    test('200 + valid JSON → AppRelease', () async {
      late Uri requested;
      final client = MockClient((req) async {
        requested = req.url;
        return http.Response(
          jsonEncode(
            _release(
              tag: 'v1.1.0',
              published: '2026-05-27T00:00:00Z',
              name: 'v1.1.0',
              body: '## Features\n- foo\n- bar',
              htmlUrl: 'https://github.com/o/r/releases/tag/v1.1.0',
            ),
          ),
          200,
        );
      });

      final release = await fetchReleaseByVersion(
        version: '1.1.0',
        client: client,
      );

      expect(requested.path, endsWith('/releases/tags/v1.1.0'));
      expect(release.tagName, 'v1.1.0');
      expect(release.version, '1.1.0');
      expect(release.name, 'v1.1.0');
      expect(release.body, '## Features\n- foo\n- bar');
      expect(release.htmlUrl, 'https://github.com/o/r/releases/tag/v1.1.0');
      expect(release.publishedAt, DateTime.utc(2026, 5, 27));
    });

    test('version 帶 build metadata → endpoint 用核心 SemVer', () async {
      late Uri requested;
      final client = MockClient((req) async {
        requested = req.url;
        return http.Response(
          jsonEncode(
            _release(tag: 'v1.1.0', published: '2026-05-27T00:00:00Z'),
          ),
          200,
        );
      });

      await fetchReleaseByVersion(version: '1.1.0+2', client: client);

      expect(requested.path, endsWith('/releases/tags/v1.1.0'));
    });
  });

  group('fetchReleaseByVersion — errors', () {
    test('404 → ReleaseCheckNotFound (tag = v1.1.0)', () async {
      final client = MockClient((_) async => http.Response('Not Found', 404));
      try {
        await fetchReleaseByVersion(version: '1.1.0', client: client);
        fail('expected throw');
      } on ReleaseCheckNotFound catch (e) {
        expect(e.tag, 'v1.1.0');
      }
    });

    test('5xx → ReleaseCheckServer(status)', () async {
      final client = MockClient((_) async => http.Response('boom', 503));
      try {
        await fetchReleaseByVersion(version: '1.1.0', client: client);
        fail('expected throw');
      } on ReleaseCheckServer catch (e) {
        expect(e.status, 503);
      }
    });

    test('429 → ReleaseCheckRateLimited', () async {
      final client = MockClient(
        (_) async => http.Response('rate limited', 429),
      );
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckRateLimited>()),
      );
    });

    test('403 + x-ratelimit-remaining: 0 → ReleaseCheckRateLimited', () async {
      final client = MockClient(
        (_) async => http.Response(
          'forbidden',
          403,
          headers: const {'x-ratelimit-remaining': '0'},
        ),
      );
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckRateLimited>()),
      );
    });

    test('200 但 body 不是 JSON object → ReleaseCheckFormat', () async {
      final client = MockClient(
        (_) async => http.Response(jsonEncode([1, 2, 3]), 200),
      );
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('200 但缺 tag_name → ReleaseCheckFormat', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'published_at': '2026-05-27T00:00:00Z'}),
          200,
        ),
      );
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('200 但 tag_name 無法 parse → ReleaseCheckFormat', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'tag_name': 'weird-tag',
            'published_at': '2026-05-27T00:00:00Z',
          }),
          200,
        ),
      );
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });

    test('SocketException → ReleaseCheckNetwork', () async {
      final client = MockClient((_) async {
        throw const SocketException('offline');
      });
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckNetwork>()),
      );
    });

    test('http.ClientException → ReleaseCheckNetwork', () async {
      final client = MockClient((_) async {
        throw http.ClientException('connection reset');
      });
      expect(
        () => fetchReleaseByVersion(version: '1.1.0', client: client),
        throwsA(isA<ReleaseCheckNetwork>()),
      );
    });

    test('TimeoutException 觸發 → ReleaseCheckTimeout', () {
      fakeAsync((async) {
        final client = MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 15));
          return http.Response(
            jsonEncode(
              _release(tag: 'v1.1.0', published: '2026-05-27T00:00:00Z'),
            ),
            200,
          );
        });

        Object? caught;
        fetchReleaseByVersion(version: '1.1.0', client: client).then(
          (_) {},
          onError: (Object e) {
            caught = e;
          },
        );

        async.elapse(const Duration(seconds: 11));

        expect(caught, isA<ReleaseCheckTimeout>());
      });
    });

    test('version 無法 parse → ReleaseCheckFormat', () async {
      final client = MockClient((_) async => http.Response('', 200));
      expect(
        () => fetchReleaseByVersion(version: 'not-a-version', client: client),
        throwsA(isA<ReleaseCheckFormat>()),
      );
    });
  });

  group('installer asset', () {
    const setup = 'Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.2.0.exe';
    final hex =
        'd92ed22396ebfcbf98225b3f3dfd8a518998478e59819827c088e9bf620e3aa8';

    Map<String, dynamic> asset(String name, {Object? digest, Object? size}) => {
      'name': name,
      'browser_download_url':
          'https://github.com/o/r/releases/download/v1.2.0/$name',
      'size': size ?? 18000000,
      'digest': digest,
    };

    Future<AppRelease> fetchWith(Object? assets) async {
      final client = MockClient(
        (_) async => _ok([
          _release(
            tag: 'v1.2.0',
            published: '2026-05-13T00:00:00Z',
            assets: assets,
          ),
        ]),
      );
      return (await fetchNewerReleases(
        currentVersion: '1.0.0',
        client: client,
      )).single;
    }

    test(
      'picks the installer asset matching the version and parses its digest',
      () async {
        final r = await fetchWith([
          asset('other.zip'),
          asset(setup, digest: 'sha256:${hex.toUpperCase()}'),
        ]);
        expect(r.installer!.name, setup);
        expect(r.installer!.size, 18000000);
        expect(r.installer!.url.toString(), endsWith('/$setup'));
        expect(r.installer!.sha256, hex);
      },
    );

    test(
      'installer sha256 is null when digest is missing or not sha256',
      () async {
        for (final digest in [null, 'sha512:$hex', 'sha256:xyz']) {
          final r = await fetchWith([asset(setup, digest: digest)]);
          expect(r.installer!.sha256, isNull, reason: '$digest');
        }
      },
    );

    test('installer is null when no asset matches the version', () async {
      expect((await fetchWith([asset('other.zip')])).installer, isNull);
      expect((await fetchWith(null)).installer, isNull);
    });

    test('malformed assets never fail the release', () async {
      expect((await fetchWith('oops')).installer, isNull);
      final r = await fetchWith([
        'junk',
        {'name': setup},
        asset(setup, size: 'big'),
        asset(setup),
      ]);
      expect(r.installer!.size, 18000000);
    });

    test('fetchReleaseByVersion also parses the installer asset', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode(
            _release(
              tag: 'v1.2.0',
              published: '2026-05-13T00:00:00Z',
              assets: [asset(setup, digest: 'sha256:$hex')],
            ),
          ),
          200,
        ),
      );
      final r = await fetchReleaseByVersion(version: '1.2.0', client: client);
      expect(r.installer!.sha256, hex);
    });
  });
}
