import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_svg/flutter_html_svg.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/log_sanitize.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/html_linkify.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';

/// [AppHtml] 掛上的 flutter_html extension：SVG、表格（過寬時水平捲動）、勾選框。
final List<HtmlExtension> appHtmlExtensions = [
  // 表格寬度超過容器時改為水平捲動，避免窄視窗溢出。
  TagWrapExtension(
    tagsToWrap: {'table'},
    builder: (child) =>
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: child),
  ),
  const _SvgWithAltExtension(),
  // GFM task list 的勾選框；flutter_html 本身不渲染 <input>。
  TagExtension(tagsToExtend: {'input'}, builder: _buildCheckbox),
  const TableHtmlExtension(),
];

/// [AppHtml] 能渲染的標籤：flutter_html 內建加上 [appHtmlExtensions]。
/// 不在其中的元素會被 flutter_html 連同內文整個丟掉。
final Set<String> appHtmlSupportedTags = {
  for (final e in [...HtmlParser.builtIns, ...appHtmlExtensions])
    ...e.supportedTags,
};

/// `<input type="checkbox">` 依 `checked` 屬性畫成勾選圖示；其他 input 不顯示。
Widget _buildCheckbox(ExtensionContext context) {
  if (context.attributes['type'] != 'checkbox') return const SizedBox.shrink();
  final checked = context.attributes.containsKey('checked');
  return Padding(
    padding: const EdgeInsets.only(right: 4),
    child: Icon(
      checked ? Icons.check_box : Icons.check_box_outline_blank,
      size: 18,
    ),
  );
}

/// 與 [SvgHtmlExtension] 相同，但網路 SVG 圖片載入失敗時退回顯示 `alt` 文字
/// （上游未接 `errorBuilder`，失敗時會變成寬度 0 而整個隱形，連結也點不到）。
class _SvgWithAltExtension extends SvgHtmlExtension {
  /// 建立 [_SvgWithAltExtension]。
  const _SvgWithAltExtension();

  @override
  InlineSpan build(ExtensionContext context) {
    final element = context.styledElement;
    final uri = Uri.tryParse(context.attributes['src'] ?? '');
    if (element is! ImageElement ||
        uri == null ||
        !(uri.isScheme('http') || uri.isScheme('https'))) {
      return super.build(context);
    }
    final size = Style(
      width: element.width,
      height: element.height,
    ).merge(element.style);
    return WidgetSpan(
      child: CssBoxWidget(
        style: element.style,
        childIsReplaced: true,
        child: SvgPicture.network(
          element.src,
          width: size.width?.value,
          height: size.height?.value,
          errorBuilder: (_, error, stackTrace) {
            Logger('ui.html').warning(
              'SVG image failed to load (src=${sanitizeUrl(element.src)})',
              error,
              stackTrace,
            );
            return Text(element.alt ?? '');
          },
        ),
      ),
    );
  }
}

/// 渲染 HTML 的共用元件：自動把純文字 `http(s)` 網址轉成可點連結（含內容既有的
/// `<a href>`），點擊以系統瀏覽器開啟。預設支援 SVG 圖片與 `<table>` 表格（過寬時可水平捲動）。
///
/// 連結採全應用統一的靜態 primary 連結色（[linkBaseColor]）+ 底線，對齊既有行內
/// 連結風格；不做 per-link hover。呼叫端可透過 [style] 覆蓋 `body`／`p` 等標籤樣式
/// （疊在預設 `a` 樣式之後）。
class AppHtml extends StatelessWidget {
  /// 建立 [AppHtml]。[data] 為 HTML 字串；[style] 為額外的 flutter_html 標籤樣式。
  const AppHtml({super.key, required this.data, this.style = const {}});

  /// 要渲染的 HTML 內容。
  final String data;

  /// 額外的標籤樣式覆寫（疊在預設 `a` 樣式之後）。
  final Map<String, Style> style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Html(
      data: linkifyHtml(data),
      extensions: appHtmlExtensions,
      onLinkTap: (url, _, _) => unawaited(openExternalUrlString(url)),
      style: {
        'a': Style(
          color: linkBaseColor(theme),
          textDecoration: TextDecoration.underline,
          // 根樣式取自 DefaultTextStyle，會帶入正文色的 decorationColor；不明確指定的話
          // 底線會是正文色而非連結色。
          textDecorationColor: linkBaseColor(theme),
        ),
        ...style,
      },
    );
  }
}
