import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/release_notes_content.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/legacy_material_bridge.dart';

import '../../helpers/fake_url_launcher.dart';
import '../../helpers/release_body_fixtures.dart';

/// 蒐集目前畫面上所有 [RichText] 的純文字並串接，用來檢查渲染結果。
String _renderedText(WidgetTester tester) {
  final buffer = StringBuffer();
  for (final element in find.byType(RichText).evaluate()) {
    buffer.write((element.widget as RichText).text.toPlainText());
  }
  return buffer.toString();
}

/// 回傳畫面上文字恰為 [text] 的 span 實際套用的字級（含從父 span 繼承的樣式）。
double? _fontSizeOf(WidgetTester tester, String text) {
  double? found;

  /// 帶著繼承下來的 [inherited] 樣式走訪 [span]。
  void visit(InlineSpan span, TextStyle? inherited) {
    final style = inherited?.merge(span.style) ?? span.style;
    if (span is TextSpan) {
      if (span.text?.trim() == text) found ??= style?.fontSize;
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

/// 以 [body] 渲染 [ReleaseNotesContent]，外層寬度限制為 [width]。
Future<void> _pumpNotes(
  WidgetTester tester,
  String body, {
  double width = 600,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        builder: (context, child) => LegacyMaterialBridge(child: child!),
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Center(
              child: SizedBox(
                width: width,
                child: ReleaseNotesContent(
                  release: AppRelease(
                    tagName: 'v1.0.0',
                    version: '1.0.0',
                    name: 'v1.0.0',
                    body: body,
                    htmlUrl: 'https://github.com/o/r/releases/tag/v1.0.0',
                    publishedAt: DateTime.utc(2026, 5, 27),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('releaseNotesHtml', () {
    test('保留原生 HTML：連結包圖片、sub', () {
      final out = releaseNotesHtml(
        '<a href="https://x.test/dl"><img src="https://x.test/b.svg" '
        'alt="DL" height="80"></a>\n\n<sub>tm</sub>',
      );
      expect(out, contains('<a href="https://x.test/dl"><img'));
      expect(out, contains('<sub>tm</sub>'));
    });

    test('GFM 表格與提示框', () {
      expect(releaseNotesHtml('|a|b|\n|-|-|\n|1|2|'), contains('<table>'));
      expect(
        releaseNotesHtml('> [!CAUTION]\n> careful'),
        contains('markdown-alert'),
      );
    });

    test('flutter_html 不支援的標籤只拆掉標籤、保留內文', () {
      expect(
        releaseNotesHtml('- feat: List<T> support by x'),
        contains('<li>feat: List support by x</li>'),
      );
    });

    test('支援的標籤與 svg 內部原樣保留', () {
      expect(
        releaseNotesHtml('<details><summary>S</summary>body</details>'),
        contains('<details><summary>S</summary>body</details>'),
      );
      expect(releaseNotesHtml('<kbd>Ctrl</kbd>'), contains('<kbd>Ctrl</kbd>'));
      expect(
        releaseNotesHtml('<svg width="10"><path d="M0 0"></path></svg>'),
        contains('<path d="M0 0"></path>'),
      );
    });

    test('task list 不丟例外、保留項目文字', () {
      expect(releaseNotesHtml('- [x] item'), contains('item'));
    });

    test('轉換失敗時退回跳脫後的純文字', () {
      final out = releaseNotesHtml('${'>' * 5000} x');
      expect(out, startsWith('&gt;&gt;&gt;'));
      expect(out, isNot(contains('<blockquote')));
    });

    test('套用 GitHub 精簡連結', () {
      expect(
        releaseNotesHtml('by @GoneTone in ${AppRepo.githubUrl}/pull/70'),
        contains('>#70</a>'),
      );
    });
  });

  testWidgets('連結前後空白正確', (tester) async {
    await _pumpNotes(
      tester,
      'images by @GoneTone in ${AppRepo.githubUrl}/pull/70',
    );
    final text = _renderedText(tester);
    expect(text, contains('@GoneTone in #70'));
    expect(text, isNot(contains('@GoneTone  in')));
  });

  testWidgets('不外露 HTML 原始碼', (tester) async {
    await _pumpNotes(
      tester,
      '## Download\n\nline one<br>line two\n\n'
      '> [!CAUTION]\n> careful\n\n'
      '|a|b|\n|-|-|\n|1|2|\n\n'
      '<sub>trademark</sub>',
    );
    final text = _renderedText(tester);
    expect(text, contains('trademark'));
    expect(text, contains('careful'));
    for (final raw in ['<sub', '<br', '<table', '[!CAUTION]']) {
      expect(text, isNot(contains(raw)), reason: raw);
    }
  });

  testWidgets('literal angle brackets stay visible', (tester) async {
    await _pumpNotes(tester, '`List<String>` and a < b');
    final text = _renderedText(tester);
    expect(text, contains('List<String>'));
    expect(text, contains('a < b'));
  });

  testWidgets('narrow table does not overflow', (tester) async {
    final header = List.generate(8, (i) => 'column$i').join('|');
    final sep = List.filled(8, '-').join('|');
    final row = List.generate(8, (i) => 'value$i').join('|');
    await _pumpNotes(tester, '|$header|\n|$sep|\n|$row|', width: 320);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不支援的標籤後文不被吞掉', (tester) async {
    await _pumpNotes(tester, '- feat: List<T> support by someone');
    expect(_renderedText(tester), contains('List support by someone'));
  });

  testWidgets('v1.9.0 實際內容正確渲染', (tester) async {
    await _pumpNotes(tester, releaseBodyV190);
    expect(tester.takeException(), isNull);
    final text = _renderedText(tester);
    expect(text, contains('@GoneTone in #201'));
    expect(text, contains('v1.8.0...v1.9.0'));
    expect(text, contains('Google LLC'));
    for (final raw in ['](', '<a', '<img', '<sub', '[!CAUTION]']) {
      expect(text, isNot(contains(raw)), reason: raw);
    }
  });

  testWidgets('點擊連結內的徽章圖片（SVG／PNG）會開啟該連結', (tester) async {
    final launcher = installFakeUrlLauncher();
    await _pumpNotes(
      tester,
      '<a href="https://x.test/win"><img src="https://example.invalid/w.svg" '
      'alt="Download for Windows" height="80"></a> '
      '<a href="https://x.test/play"><img src="https://example.invalid/p.png" '
      'alt="Get it on Google Play" height="80"></a>',
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download for Windows'));
    await tester.tap(find.text('Get it on Google Play'));
    await tester.pumpAndSettle();

    expect(launcher.launched, ['https://x.test/win', 'https://x.test/play']);
  });

  testWidgets('標題字級依序為 22／18／16，正文 14', (tester) async {
    await _pumpNotes(tester, '# Head1\n\n## Head2\n\n### Head3\n\nBodyText');
    expect(_fontSizeOf(tester, 'Head1'), 22);
    expect(_fontSizeOf(tester, 'Head2'), 18);
    expect(_fontSizeOf(tester, 'Head3'), 16);
    expect(_fontSizeOf(tester, 'BodyText'), 14);
  });
}
