import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:pub_semver/pub_semver.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/windows_installer.dart';

/// Release 中的 Windows 安裝檔資產。
class InstallerAsset {
  /// 建立 [InstallerAsset]。
  const InstallerAsset({
    required this.name,
    required this.url,
    required this.size,
    required this.sha256,
  });

  /// 資產檔名。
  final String name;

  /// 下載網址。
  final Uri url;

  /// 檔案大小（bytes）。
  final int size;

  /// 64 字元小寫 hex 的 SHA-256；GitHub 未提供或格式不符時為 `null`。
  final String? sha256;
}

/// 單筆 GitHub Release 的資料。
class AppRelease {
  /// 建立 [AppRelease]。
  const AppRelease({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.publishedAt,
    this.installer,
  });

  /// 例 "v1.2.0"
  final String tagName;

  /// 例 "1.2.0"（剝掉 "v"）
  final String version;

  /// Release 標題。
  final String name;

  /// Markdown 格式的 release notes。
  final String body;

  /// GitHub Release 頁面 URL。
  final String htmlUrl;

  /// 發佈時間。
  final DateTime publishedAt;

  /// 對應此版本的 Windows 安裝檔；Release 沒附時為 `null`。
  final InstallerAsset? installer;
}

/// [fetchNewerReleases] 失敗時拋出的 sealed 類別。
sealed class ReleaseCheckError implements Exception {
  const ReleaseCheckError();
}

/// 網路連線失敗。
class ReleaseCheckNetwork extends ReleaseCheckError {
  /// 建立 [ReleaseCheckNetwork]。
  const ReleaseCheckNetwork();
}

/// 請求超時。
class ReleaseCheckTimeout extends ReleaseCheckError {
  /// 建立 [ReleaseCheckTimeout]。
  const ReleaseCheckTimeout();
}

/// GitHub API rate limit 超限。
class ReleaseCheckRateLimited extends ReleaseCheckError {
  /// 建立 [ReleaseCheckRateLimited]。
  const ReleaseCheckRateLimited();
}

/// GitHub API 回傳非 200 錯誤碼。
class ReleaseCheckServer extends ReleaseCheckError {
  /// 建立 [ReleaseCheckServer]，需提供 HTTP [status] 碼。
  const ReleaseCheckServer(this.status);

  /// HTTP status code。
  final int status;
}

/// API 回應格式不符預期。
class ReleaseCheckFormat extends ReleaseCheckError {
  /// 建立 [ReleaseCheckFormat]。
  const ReleaseCheckFormat();
}

/// 找不到指定 tag 對應的 release（HTTP 404）。
class ReleaseCheckNotFound extends ReleaseCheckError {
  /// 建立 [ReleaseCheckNotFound]，[tag] 為查詢的 tag（含 v 前綴）。
  const ReleaseCheckNotFound(this.tag);

  /// 查詢的 tag，例如 `v1.1.0`。
  final String tag;
}

/// 內部 helper：剝掉 leading 'v' 後嘗試 Version.parse；無法 parse 則回 null。
Version? _parseTag(String tag) {
  final stripped = tag.startsWith('v') ? tag.substring(1) : tag;
  try {
    return Version.parse(stripped);
  } catch (_) {
    return null;
  }
}

/// 符合 `sha256:<64 hex>` 的 GitHub asset digest。
final RegExp _sha256Digest = RegExp(r'^sha256:([0-9a-fA-F]{64})$');

/// 從 release JSON 的 `assets` 挑出 [version] 的安裝檔；格式異常的項目略過，找不到回 null。
InstallerAsset? _parseInstaller(Object? assets, String version) {
  if (assets is! List) return null;
  final fileName = WindowsInstaller.fileName(version);
  for (final a in assets) {
    if (a is! Map || a['name'] != fileName) continue;
    final url = Uri.tryParse(a['browser_download_url']?.toString() ?? '');
    final size = a['size'];
    if (url == null || !url.hasScheme || size is! int) continue;
    return InstallerAsset(
      name: fileName,
      url: url,
      size: size,
      sha256: _sha256Digest
          .firstMatch(a['digest']?.toString() ?? '')
          ?.group(1)
          ?.toLowerCase(),
    );
  }
  return null;
}

/// 把 UTF-8 [bytes] 解成 JSON；格式錯誤拋 [FormatException]（供背景 isolate 呼叫）。
dynamic _decodeJsonBytes(List<int> bytes) => jsonDecode(utf8.decode(bytes));

/// 在背景 isolate 解 JSON；closure 建在頂層函式內，只捕獲 [bytes]。
Future<dynamic> _decodeJsonInBackground(List<int> bytes) =>
    Isolate.run(() => _decodeJsonBytes(bytes));

/// 共用 GET + 解析骨架：對 [uri] 發 GitHub API 請求，統一處理
/// 超時 / 網路 / rate limit / 一般非 200 / JSON 解碼錯誤，回傳已
/// `jsonDecode` 的 body。
///
/// [specialStatusErrors] 讓 caller 宣告「特定 status code 要對應到自訂
/// [ReleaseCheckError]」（例如 `fetchReleaseByVersion` 用 `{404:
/// ReleaseCheckNotFound(tag)}`）；這些 status 會在 rate limit / 一般非 200
/// 檢查之前優先觸發，避免被通用分支吃掉。
///
/// 失敗時拋 [ReleaseCheckError] 的具體子類。
Future<dynamic> _githubGet(
  Uri uri, {
  required http.Client client,
  Map<int, ReleaseCheckError> specialStatusErrors = const {},
}) async {
  final http.Response resp;
  try {
    resp = await client
        .get(uri, headers: const {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 10));
  } on TimeoutException {
    throw const ReleaseCheckTimeout();
  } on SocketException {
    throw const ReleaseCheckNetwork();
  } on http.ClientException {
    throw const ReleaseCheckNetwork();
  }

  final special = specialStatusErrors[resp.statusCode];
  if (special != null) {
    throw special;
  }
  if (resp.statusCode == 429 ||
      (resp.statusCode == 403 &&
          resp.headers['x-ratelimit-remaining'] == '0')) {
    throw const ReleaseCheckRateLimited();
  }
  if (resp.statusCode != 200) {
    throw ReleaseCheckServer(resp.statusCode);
  }

  try {
    return await _decodeJsonInBackground(resp.bodyBytes);
  } on FormatException {
    throw const ReleaseCheckFormat();
  }
}

/// 抓 GitHub Releases API，過濾 prerelease/draft，回傳比 [currentVersion]
/// 新的 release（新到舊）。空 list = 無更新。
///
/// [currentVersion] 可帶 SemVer build metadata（例如 `1.0.0+1`，這是
/// Flutter `pubspec.yaml` / `PackageInfo.version` 的標準格式）；依 SemVer
/// 2.0 build metadata 不影響比較。本專案 GitHub release tag 慣例為純
/// `vX.Y.Z`（不含 build metadata），因此 `1.0.0+1` 與 tag `v1.0.0` 視為
/// 相等、不會被誤判為「有新版本」。
///
/// 失敗時拋 [ReleaseCheckError] 的具體子類。
Future<List<AppRelease>> fetchNewerReleases({
  required String currentVersion,
  required http.Client client,
}) async {
  final Version current;
  try {
    current = Version.parse(currentVersion);
  } catch (_) {
    throw const ReleaseCheckFormat();
  }

  final uri = Uri.parse('${AppRepo.apiBase}/releases');
  final decoded = await _githubGet(uri, client: client);
  if (decoded is! List) throw const ReleaseCheckFormat();

  final out = <AppRelease>[];
  for (final raw in decoded) {
    if (raw is! Map) continue;
    if (raw['draft'] == true) continue;
    if (raw['prerelease'] == true) continue;
    final tag = raw['tag_name'];
    if (tag is! String) continue;
    final parsed = _parseTag(tag);
    if (parsed == null) continue;
    if (parsed <= current) continue;
    final published = DateTime.tryParse(raw['published_at']?.toString() ?? '');
    if (published == null) continue;
    out.add(
      AppRelease(
        tagName: tag,
        version: parsed.toString(),
        name: (raw['name'] as String?) ?? '',
        body: (raw['body'] as String?) ?? '',
        htmlUrl: (raw['html_url'] as String?) ?? '',
        publishedAt: published,
        installer: _parseInstaller(raw['assets'], parsed.toString()),
      ),
    );
  }

  out.sort(
    (a, b) => Version.parse(b.version).compareTo(Version.parse(a.version)),
  );
  return out;
}

/// 抓指定 [version] 對應的單一 GitHub Release。
///
/// [version] 可帶 SemVer build metadata（例如 `1.1.0+2`，這是 Flutter
/// `pubspec.yaml` / `PackageInfo.version` 的標準格式）；內部會剝掉 build
/// metadata、補上 `v` 前綴後組成 tag（如 `v1.1.0`）查詢。
///
/// 與 [fetchNewerReleases] 不同，這個函式不過濾 `draft` / `prerelease`；
/// 使用者主動查指定 tag 即表示想看那個版本，無論其發佈狀態。
///
/// 失敗時拋 [ReleaseCheckError] 的具體子類；指定 tag 不存在時拋
/// [ReleaseCheckNotFound]。
Future<AppRelease> fetchReleaseByVersion({
  required String version,
  required http.Client client,
}) async {
  final Version parsed;
  try {
    parsed = Version.parse(version);
  } catch (_) {
    throw const ReleaseCheckFormat();
  }
  final core = '${parsed.major}.${parsed.minor}.${parsed.patch}';
  final tag = 'v$core';
  final uri = Uri.parse('${AppRepo.apiBase}/releases/tags/$tag');

  final decoded = await _githubGet(
    uri,
    client: client,
    specialStatusErrors: {404: ReleaseCheckNotFound(tag)},
  );
  if (decoded is! Map) throw const ReleaseCheckFormat();
  final raw = decoded;
  final tagName = raw['tag_name'];
  if (tagName is! String) throw const ReleaseCheckFormat();
  final parsedTag = _parseTag(tagName);
  if (parsedTag == null) throw const ReleaseCheckFormat();
  final published = DateTime.tryParse(raw['published_at']?.toString() ?? '');
  if (published == null) throw const ReleaseCheckFormat();

  return AppRelease(
    tagName: tagName,
    version: parsedTag.toString(),
    name: (raw['name'] as String?) ?? '',
    body: (raw['body'] as String?) ?? '',
    htmlUrl: (raw['html_url'] as String?) ?? '',
    publishedAt: published,
    installer: _parseInstaller(raw['assets'], parsedTag.toString()),
  );
}
