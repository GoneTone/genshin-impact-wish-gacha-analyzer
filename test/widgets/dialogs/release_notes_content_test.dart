import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/app_release_checker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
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

/// 回傳滑鼠移到 [position] 時顯示的游標。
Future<MouseCursor?> _cursorAt(WidgetTester tester, Offset position) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  await mouse.moveTo(position);
  await tester.pump();
  final cursor = RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(
    1,
  );
  await mouse.removePointer();
  return cursor;
}

/// 回傳畫面上第一段 [text] 所在的範圍（全域座標）。
Rect _rectOf(WidgetTester tester, String text) {
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final start = paragraph.text.toPlainText().indexOf(text);
    if (start < 0) continue;
    return paragraph
        .getBoxesForSelection(
          TextSelection(baseOffset: start, extentOffset: start + text.length),
        )
        .first
        .toRect()
        .shift(paragraph.localToGlobal(Offset.zero));
  }
  throw StateError('text not found: $text');
}

/// 測試用的 release 頁網址。
const String _pageUrl = 'https://github.com/o/r/releases/tag/v1.0.0';

/// v1.9.0 下載段落的 Windows 安裝檔網址。
const String _exeUrl =
    '${AppRepo.githubUrl}/releases/download/v1.9.0/'
    'Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.9.0.exe';

/// Google Play 商店頁網址。
const String _playUrl =
    'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha';

/// 以桌面版規則轉換 [body]，供不在意平台的既有測試使用。
String _html(String body) =>
    releaseNotesHtml(body, isAndroid: false, releasePageUrl: _pageUrl);

/// 以 [body] 渲染 [ReleaseNotesContent]，外層寬度限制為 [width]；
/// [isAndroid] 決定以哪個平台的規則顯示。
Future<void> _pumpNotes(
  WidgetTester tester,
  String body, {
  double width = 600,
  bool isAndroid = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [isAndroidProvider.overrideWithValue(isAndroid)],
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
                    htmlUrl: _pageUrl,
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
      final out = _html(
        '<a href="https://x.test/dl"><img src="https://x.test/b.svg" '
        'alt="DL" height="80"></a>\n\n<sub>tm</sub>',
      );
      expect(out, contains('<a href="https://x.test/dl"><img'));
      expect(out, contains('<sub>tm</sub>'));
    });

    test('GFM 表格與提示框', () {
      expect(_html('|a|b|\n|-|-|\n|1|2|'), contains('<table>'));
      expect(_html('> [!CAUTION]\n> careful'), contains('markdown-alert'));
    });

    test('flutter_html 不支援的標籤只拆掉標籤、保留內文', () {
      expect(
        _html('- feat: List<T> support by x'),
        contains('<li>feat: List support by x</li>'),
      );
    });

    test('支援的標籤與 svg 內部原樣保留', () {
      expect(
        _html('<details><summary>S</summary>body</details>'),
        contains('<details><summary>S</summary>body</details>'),
      );
      expect(_html('<kbd>Ctrl</kbd>'), contains('<kbd>Ctrl</kbd>'));
      expect(
        _html('<svg width="10"><path d="M0 0"></path></svg>'),
        contains('<path d="M0 0"></path>'),
      );
    });

    test('task list 不丟例外、保留項目文字', () {
      expect(_html('- [x] item'), contains('item'));
    });

    test('套用 GitHub 精簡連結', () {
      expect(
        _html('by @GoneTone in ${AppRepo.githubUrl}/pull/70'),
        contains('>#70</a>'),
      );
    });
  });

  group('依平台調整下載徽章', () {
    test('Windows 只移除 Windows 徽章', () {
      final out = releaseNotesHtml(
        releaseBodyV190,
        isAndroid: false,
        releasePageUrl: _pageUrl,
      );
      expect(out, isNot(contains('.exe')));
      expect(out, contains('href="$_playUrl"'));
      expect(out, contains('markdown-alert'));
      expect(out, contains('Google LLC'));
    });

    test('Android 移除 Play 徽章、提示框、商標聲明，Windows 徽章改連 release 頁', () {
      final out = releaseNotesHtml(
        releaseBodyV190,
        isAndroid: true,
        releasePageUrl: _pageUrl,
      );
      expect(out, isNot(contains('play.google.com')));
      expect(out, isNot(contains('markdown-alert')));
      expect(out, isNot(contains('Google LLC')));
      expect(out, isNot(contains('.exe')));
      expect(out, contains('<a href="$_pageUrl"><img'));
    });

    test('正文純文字 Play 連結保留', () {
      for (final android in [false, true]) {
        expect(
          releaseNotesHtml(
            'Get it (<$_playUrl>).',
            isAndroid: android,
            releasePageUrl: _pageUrl,
          ),
          contains('href="$_playUrl"'),
          reason: 'isAndroid=$android',
        );
      }
    });

    test('Android 只移除提到 Google Play 的提示框', () {
      final out = releaseNotesHtml(
        '> [!CAUTION]\n> careful',
        isAndroid: true,
        releasePageUrl: _pageUrl,
      );
      expect(out, contains('careful'));
    });

    test('其他 repo 的 exe 徽章不動', () {
      const other = 'https://github.com/x/y/releases/download/v1/a.exe';
      final out = releaseNotesHtml(
        '<a href="$other"><img src="b.svg"></a>',
        isAndroid: false,
        releasePageUrl: _pageUrl,
      );
      expect(out, contains('href="$other"'));
    });

    test('Android 移除商標聲明後不留空段落', () {
      final out = releaseNotesHtml(
        releaseBodyV190,
        isAndroid: true,
        releasePageUrl: _pageUrl,
      );
      expect(out, isNot(contains('<p></p>')));
    });

    test('移除徽章時一併移除與鄰近徽章之間的空白，剩下的徽章不會內縮', () {
      expect(
        releaseNotesHtml(
          releaseBodyV190,
          isAndroid: false,
          releasePageUrl: _pageUrl,
        ),
        contains('<p><a href="$_playUrl">'),
      );
      expect(
        releaseNotesHtml(
          releaseBodyV190,
          isAndroid: true,
          releasePageUrl: _pageUrl,
        ),
        contains('height="80"></a></p>'),
      );
    });

    test('Windows 徽章比對不分大小寫，也認 latest/download', () {
      for (final href in [
        _exeUrl.toUpperCase(),
        '${AppRepo.githubUrl}/releases/latest/download/Setup.exe',
      ]) {
        final out = releaseNotesHtml(
          '<a href="$href"><img src="b.svg"></a>',
          isAndroid: true,
          releasePageUrl: _pageUrl,
        );
        expect(out, contains('href="$_pageUrl"'), reason: href);
      }
    });

    test('提示框內的商標聲明只計一次移除', () {
      final records = <LogRecord>[];
      final previous = Logger.root.level;
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(records.add);
      addTearDown(() {
        sub.cancel();
        Logger.root.level = previous;
      });
      releaseNotesHtml(
        '> [!CAUTION]\n> Google Play <sub>Google Play tm</sub>',
        isAndroid: true,
        releasePageUrl: _pageUrl,
      );
      expect(records.map((r) => r.message), contains(contains('removed=1 ')));
    });

    test('沒有徽章的內容兩平台都不變', () {
      const body = '## Hi\n\n- fix by @GoneTone';
      expect(
        releaseNotesHtml(body, isAndroid: true, releasePageUrl: _pageUrl),
        releaseNotesHtml(body, isAndroid: false, releasePageUrl: _pageUrl),
      );
    });
  });

  testWidgets('Android 點 Windows 徽章開啟 release 頁', (tester) async {
    final launcher = installFakeUrlLauncher();
    await _pumpNotes(
      tester,
      '<a href="$_exeUrl"><img src="https://example.invalid/w.svg" '
      'alt="Download for Windows" height="80"></a>',
      isAndroid: true,
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download for Windows'));
    await tester.pumpAndSettle();

    expect(launcher.launched, [_pageUrl]);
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

  testWidgets('滑鼠游標：文字為選取、連結與徽章為手指、空白處為箭頭', (tester) async {
    await _pumpNotes(
      tester,
      'Short text\n\n'
      '- Bullet [docs](https://x.test/docs) and **[bold](https://x.test/b)**\n\n'
      '`code` https://x.test/plain\n\n'
      '<a href="https://x.test/win"><img src="https://example.invalid/w.svg" '
      'alt="Download for Windows" height="80"></a>',
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();

    final text = _rectOf(tester, 'Short text');
    final cursors = {
      'text': await _cursorAt(tester, text.center),
      'code': await _cursorAt(tester, _rectOf(tester, 'code').center),
      'right of text': await _cursorAt(
        tester,
        text.centerRight + const Offset(100, 0),
      ),
      'below text': await _cursorAt(
        tester,
        text.bottomLeft + const Offset(5, 6),
      ),
      'link': await _cursorAt(tester, _rectOf(tester, 'docs').center),
      'bold link': await _cursorAt(tester, _rectOf(tester, 'bold').center),
      'plain url': await _cursorAt(
        tester,
        _rectOf(tester, 'x.test/plain').center,
      ),
      'badge': await _cursorAt(
        tester,
        tester.getCenter(find.text('Download for Windows')),
      ),
    };

    expect(cursors, {
      'text': SystemMouseCursors.text,
      'code': SystemMouseCursors.text,
      'right of text': SystemMouseCursors.basic,
      'below text': SystemMouseCursors.basic,
      'link': SystemMouseCursors.click,
      'bold link': SystemMouseCursors.click,
      'plain url': SystemMouseCursors.click,
      'badge': SystemMouseCursors.click,
    });
  });

  testWidgets('標題字級依序為 22／18／16，正文 14', (tester) async {
    await _pumpNotes(tester, '# Head1\n\n## Head2\n\n### Head3\n\nBodyText');
    expect(_fontSizeOf(tester, 'Head1'), 22);
    expect(_fontSizeOf(tester, 'Head2'), 18);
    expect(_fontSizeOf(tester, 'Head3'), 16);
    expect(_fontSizeOf(tester, 'BodyText'), 14);
  });
}
