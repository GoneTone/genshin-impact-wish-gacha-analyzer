import 'package:material_ui/material_ui.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_html_svg/flutter_html_svg.dart';
import 'package:flutter_html_table/flutter_html_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_html.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/legacy_material_bridge.dart';

/// 回傳文字恰為 [text] 的 span 實際套用的樣式（含從父 span 繼承的樣式）。
TextStyle? _styleOf(WidgetTester tester, String text) {
  TextStyle? found;

  /// 帶著繼承下來的 [inherited] 樣式走訪 [span]。
  void visit(InlineSpan span, TextStyle? inherited) {
    final style = inherited?.merge(span.style) ?? span.style;
    if (span is TextSpan) {
      if (span.text?.trim() == text) found ??= style;
      for (final child in span.children ?? const <InlineSpan>[]) {
        visit(child, style);
      }
    }
  }

  for (final element in find.byType(RichText).evaluate()) {
    visit((element.widget as RichText).text, null);
  }
  return found;
}

void main() {
  testWidgets('純文字網址被渲染成連結文字', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppHtml(data: 'visit https://example.com now')),
      ),
    );
    // AppHtml 內部組一個 flutter_html 的 Html；連結文字應出現在 rich text 中。
    expect(find.byType(Html), findsOneWidget);
    expect(
      find.textContaining('https://example.com', findRichText: true),
      findsWidgets,
    );
  });

  testWidgets('onLinkTap 已接上（callback 非 null）', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppHtml(data: 'see https://example.com')),
      ),
    );
    final html = tester.widget<Html>(find.byType(Html));
    expect(html.onLinkTap, isNotNull);
  });

  testWidgets('呼叫端 style 覆蓋預設 a 樣式', (tester) async {
    final overrideAnchor = Style(color: Colors.red);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppHtml(
            data: 'see https://example.com',
            style: {'a': overrideAnchor},
          ),
        ),
      ),
    );
    final html = tester.widget<Html>(find.byType(Html));
    expect(identical(html.style['a'], overrideAnchor), isTrue);
  });

  testWidgets('預設掛上 SVG 與表格 extension', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppHtml(data: 'x')),
      ),
    );
    final html = tester.widget<Html>(find.byType(Html));
    expect(html.extensions.whereType<SvgHtmlExtension>(), hasLength(1));
    expect(html.extensions.whereType<TableHtmlExtension>(), hasLength(1));
  });

  testWidgets('table 內容會渲染', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppHtml(
            data: '<table><tr><th>H1</th></tr><tr><td>C1</td></tr></table>',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('C1', findRichText: true), findsOneWidget);
  });

  testWidgets('broken image does not throw', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppHtml(
            data:
                '<p>before</p><img src="https://example.invalid/x.png" '
                'alt="Badge"><p>after</p>',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('after', findRichText: true), findsOneWidget);
  });

  testWidgets('SVG 載入失敗時顯示 alt 文字', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppHtml(
            data:
                '<img src="https://example.invalid/badge.svg" '
                'alt="Download for Windows" height="80">',
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Download for Windows'), findsOneWidget);
  });

  testWidgets('task list 勾選框顯示為圖示', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AppHtml(
            data:
                '<ul><li><input type="checkbox" checked="true">done</li>'
                '<li><input type="checkbox">todo</li></ul>',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsOneWidget);
    expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
  });

  testWidgets('連結底線顏色跟連結文字同色', (tester) async {
    final theme = buildDarkTheme();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => LegacyMaterialBridge(child: child!),
        home: const Scaffold(
          body: AppHtml(data: '<a href="https://example.com">link text</a>'),
        ),
      ),
    );
    final style = _styleOf(tester, 'link text');
    expect(style?.color, linkBaseColor(theme));
    expect(style?.decorationColor, linkBaseColor(theme));
  });
}
