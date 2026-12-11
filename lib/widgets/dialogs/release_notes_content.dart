import 'dart:convert';

import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:logging/logging.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/github_release_linkify.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_html.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/relative_time_text.dart';

/// [releaseNotesHtml] 的 logger。
final Logger _log = Logger('ui.release_notes');

/// 單一 release 的內容卡片：版本標題 + 發布時間 + release body（Markdown 夾雜 HTML）。
/// 由 `NewVersionDialog` 與 `CurrentReleaseDialog` 共用。
class ReleaseNotesContent extends ConsumerWidget {
  /// 建立 [ReleaseNotesContent]。
  const ReleaseNotesContent({super.key, required this.release});

  /// 要呈現的 release 資料。
  final AppRelease release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  release.tagName,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
                Flexible(
                  child: RelativeTimeText(
                    time: release.publishedAt,
                    templateBuilder: l.updateReleasedAt,
                    useDateOnly: true,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.s),
            Divider(height: 1, color: tokens.borderSubtle),
            const SizedBox(height: AppSpacing.s),
            if (release.body.isNotEmpty)
              SelectionArea(
                child: AppHtml(
                  data: releaseNotesHtml(
                    release.body,
                    isAndroid: ref.watch(isAndroidProvider),
                    releasePageUrl: release.htmlUrl,
                  ),
                  style: _releaseNotesStyle(theme),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 把 release [body] 轉成可交給 [AppHtml] 的 HTML：以 GitHub 網頁版規則（含表格、
/// `> [!NOTE]` 提示框）轉換，內嵌的原生 HTML 原樣保留；再拆掉 flutter_html
/// 不支援的標籤（見 [_unwrapUnsupported]），依平台調整下載徽章（見
/// [_adaptDownloadBadges]），最後套 [linkifyGithubReferences] 精簡本 repo 連結。
/// 轉換失敗時退回跳脫後的純文字，避免內容空白。
String releaseNotesHtml(
  String body, {
  required bool isAndroid,
  required String releasePageUrl,
}) {
  try {
    final fragment = html_parser.parseFragment(
      md.markdownToHtml(body, extensionSet: md.ExtensionSet.gitHubWeb),
    );
    _unwrapUnsupported(fragment);
    _adaptDownloadBadges(
      fragment,
      isAndroid: isAndroid,
      releasePageUrl: releasePageUrl,
    );
    linkifyGithubReferences(fragment);
    return fragment.outerHtml;
  } catch (e, st) {
    _log.warning(
      'Markdown conversion failed (len=${body.length}); '
      'falling back to plain text',
      e,
      st,
    );
    return const HtmlEscape().convert(body).replaceAll('\n', '<br>');
  }
}

/// 拆掉時要連內文一起留給 flutter_html 處理（不顯示）的標籤。
const Set<String> _keepUnsupported = {'script', 'style'};

/// 把 [node] 底下 flutter_html 不支援的元素（例 PR 標題裡的 `List<T>` 被解析成
/// `<t>`）換成它的子節點：flutter_html 遇到不認得的元素會連後文一起丟掉，
/// 拆掉標籤保留內文則與 GitHub 網頁的呈現一致。`<svg>` 內部交給 SVG extension，不深入。
void _unwrapUnsupported(dom.Node node) {
  for (final child in node.nodes.toList()) {
    if (child is! dom.Element) continue;
    final name = child.localName;
    if (name == 'svg' || _keepUnsupported.contains(name)) continue;
    _unwrapUnsupported(child);
    if (appHtmlSupportedTags.contains(name)) continue;
    for (final grandChild in child.nodes.toList()) {
      node.insertBefore(grandChild, child);
    }
    child.remove();
  }
}

/// 本 repo release 網址前綴（小寫），供不分大小寫比對 Windows 安裝檔連結。
final String _releasesPrefix = '${AppRepo.githubUrl}/releases/'.toLowerCase();

/// 判斷 [href] 是否為本 repo release 附件的 Windows 安裝檔（含 `latest/download`），
/// 不分大小寫。
bool _isWindowsInstaller(String href) {
  final lower = href.toLowerCase();
  return lower.startsWith(_releasesPrefix) &&
      lower.contains('/download/') &&
      (Uri.tryParse(lower)?.path.endsWith('.exe') ?? false);
}

/// 移除 [element] 與緊鄰它的一段純空白（徽章之間的分隔空格），免得剩下的徽章內縮；
/// 它原本所在的 `<p>` 因此變空時一併移除，免得留下空段落的間距。
void _removeWithEmptyParagraph(dom.Element element) {
  final parent = element.parent;
  final siblings = parent?.nodes;
  if (siblings != null) {
    final i = siblings.indexOf(element);

    /// [node] 是否為純空白文字節點。
    bool isBlank(dom.Node? node) =>
        node is dom.Text && node.text.trim().isEmpty;
    final next = i + 1 < siblings.length ? siblings[i + 1] : null;
    final prev = i > 0 ? siblings[i - 1] : null;
    if (isBlank(next)) {
      next!.remove();
    } else if (isBlank(prev)) {
      prev!.remove();
    }
  }
  element.remove();
  if (parent?.localName == 'p' &&
      parent!.children.isEmpty &&
      parent.text.trim().isEmpty) {
    parent.remove();
  }
}

/// 依平台調整 [root] 內「`<a>` 包 `<img>`」的下載徽章：使用者已在用的平台不必再
/// 顯示自己的徽章。桌面版移除 Windows 徽章；Android 移除 Play 徽章及只跟它有關的
/// 審核提示框、`<sub>` 商標聲明，並把 Windows 徽章改連 [releasePageUrl]，
/// 免得在手機上直接下載 `.exe`。正文的純文字連結不動。
void _adaptDownloadBadges(
  dom.DocumentFragment root, {
  required bool isAndroid,
  required String releasePageUrl,
}) {
  var removed = 0;
  var retargeted = 0;
  for (final a in root.querySelectorAll('a')) {
    if (a.querySelector('img') == null) continue;
    final href = a.attributes['href'] ?? '';
    final isWindows = _isWindowsInstaller(href);
    final isPlay = Uri.tryParse(href)?.host.toLowerCase() == 'play.google.com';
    if (isWindows && !isAndroid || isPlay && isAndroid) {
      _removeWithEmptyParagraph(a);
      removed++;
    } else if (isWindows) {
      a.attributes['href'] = releasePageUrl;
      retargeted++;
    }
  }
  if (isAndroid) {
    // 先移除提示框再重新查 `<sub>`，提示框內的 `<sub>` 才不會重複計數。
    for (final selector in ['.markdown-alert', 'sub']) {
      for (final e in root.querySelectorAll(selector)) {
        if (!e.text.contains('Google Play')) continue;
        _removeWithEmptyParagraph(e);
        removed++;
      }
    }
  }
  _log.fine(
    'Adapted download badges: platform=${isAndroid ? 'android' : 'desktop'} '
    'removed=$removed retargeted=$retargeted',
  );
}

/// 依 [theme] 建立 release notes 的標籤樣式，讓標題、引言／提示框、程式碼、
/// 表格與 `<sub>` 對齊 App 主題與亮暗模式。
Map<String, Style> _releaseNotesStyle(ThemeData theme) {
  final tokens = theme.gacha;
  final text = theme.textTheme;
  final codeBg = tokens.surfaceCardHigh;
  final quote = Style(
    margin: Margins.symmetric(horizontal: 0),
    padding: HtmlPaddings.only(left: AppSpacing.s),
    border: Border(left: BorderSide(color: tokens.borderSubtle, width: 3)),
  );
  final line = BorderSide(color: tokens.borderSubtle);
  // 表格外框只畫上、左，儲存格只畫右、下，拼起來即為單線格線（flutter_html 不支援 border-collapse）。
  final cell = Style(
    padding: HtmlPaddings.symmetric(vertical: 4, horizontal: 8),
    border: Border(right: line, bottom: line),
  );

  /// 以 [style] 的字級建立粗體標題樣式。
  Style heading(TextStyle? style) => Style(
    fontSize: style?.fontSize == null ? null : FontSize(style!.fontSize!),
    fontWeight: FontWeight.w700,
  );
  return {
    'body': Style(margin: Margins.zero, padding: HtmlPaddings.zero),
    // 比 App 卡片標題各大一階，拉開與正文（14）的層次；不照 GitHub 的 2／1.5 倍，
    // 免得 h1 蓋過卡片上方的版本號。
    'h1': heading(text.headlineSmall),
    'h2': heading(text.titleLarge),
    'h3': heading(text.titleMedium),
    'blockquote': quote,
    '.markdown-alert': quote,
    '.markdown-alert-title': Style(fontWeight: FontWeight.w700),
    'code': Style(backgroundColor: codeBg),
    'pre': Style(
      backgroundColor: codeBg,
      padding: HtmlPaddings.all(AppSpacing.s),
    ),
    'table': Style(
      border: Border(top: line, left: line),
    ),
    'th': cell,
    'td': cell,
    'hr': Style(
      margin: Margins.symmetric(vertical: AppSpacing.m),
      border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
    ),
    'sub': Style(fontSize: FontSize.smaller, color: tokens.textMuted),
  };
}
