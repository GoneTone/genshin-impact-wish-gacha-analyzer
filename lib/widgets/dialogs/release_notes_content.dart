import 'dart:convert';

import 'package:flutter_html/flutter_html.dart';
import 'package:logging/logging.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/github_release_linkify.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_html.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/relative_time_text.dart';

/// [releaseNotesHtml] 的 logger。
final Logger _log = Logger('ui.release_notes');

/// 單一 release 的內容卡片：版本標題 + 發布時間 + release body（Markdown 夾雜 HTML）。
/// 由 `NewVersionDialog` 與 `CurrentReleaseDialog` 共用。
class ReleaseNotesContent extends StatelessWidget {
  /// 建立 [ReleaseNotesContent]。
  const ReleaseNotesContent({super.key, required this.release});

  /// 要呈現的 release 資料。
  final AppRelease release;

  @override
  Widget build(BuildContext context) {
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
                  data: releaseNotesHtml(release.body),
                  style: _releaseNotesStyle(theme),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 把 release [body] 轉成可交給 [AppHtml] 的 HTML：先套 [linkifyGithubReferences]
/// 精簡本 repo 連結，再以 GitHub 網頁版規則（含表格、`> [!NOTE]` 提示框）轉換，
/// 內嵌的原生 HTML 原樣保留。轉換失敗時退回跳脫後的純文字，避免內容空白。
String releaseNotesHtml(String body) {
  try {
    return md.markdownToHtml(
      linkifyGithubReferences(body),
      extensionSet: md.ExtensionSet.gitHubWeb,
    );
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

/// 依 [theme] 建立 release notes 的標籤樣式，讓標題、引言／提示框、程式碼、
/// 表格與 `<sub>` 對齊 App 主題與亮暗模式。
Map<String, Style> _releaseNotesStyle(ThemeData theme) {
  final tokens = theme.gacha;
  final text = theme.textTheme;
  final codeBg = theme.colorScheme.surfaceContainerHighest;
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
    'h1': heading(text.titleLarge),
    'h2': heading(text.titleMedium),
    'h3': heading(text.titleSmall),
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
