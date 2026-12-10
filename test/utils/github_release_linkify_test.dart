import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/github_release_linkify.dart';

/// 解析 [html]、套用 [linkifyGithubReferences] 後序列化回字串。
String _run(String html) {
  final fragment = html_parser.parseFragment(html);
  linkifyGithubReferences(fragment);
  return fragment.outerHtml;
}

/// Markdown 自動連結產生的 `<a>`（顯示文字即網址）。
String _auto(String url) => '<a href="$url">$url</a>';

void main() {
  const base = AppRepo.githubUrl;

  group('linkifyGithubReferences — 網址型', () {
    test('PR 連結轉成 #N', () {
      expect(_run(_auto('$base/pull/70')), '<a href="$base/pull/70">#70</a>');
    });

    test('Issue 連結轉成 #N', () {
      expect(
        _run(_auto('$base/issues/123')),
        '<a href="$base/issues/123">#123</a>',
      );
    });

    test('compare 連結轉成比較區間', () {
      expect(
        _run(_auto('$base/compare/v1.0.0...v1.1.0')),
        '<a href="$base/compare/v1.0.0...v1.1.0">v1.0.0...v1.1.0</a>',
      );
    });

    test('commit 連結轉成前 7 碼短 SHA', () {
      const sha = '0123456789abcdef0123456789abcdef01234567';
      expect(
        _run(_auto('$base/commit/$sha')),
        '<a href="$base/commit/$sha">0123456</a>',
      );
    });
  });

  group('linkifyGithubReferences — @提及', () {
    test('一般使用者轉成個人頁連結', () {
      expect(
        _run('<p>by @GoneTone</p>'),
        '<p>by <a href="https://github.com/GoneTone">@GoneTone</a></p>',
      );
    });

    test('[bot] 後綴轉成 app 連結並保留 [bot] 顯示', () {
      expect(
        _run('@dependabot[bot]'),
        '<a href="https://github.com/apps/dependabot">@dependabot[bot]</a>',
      );
    });

    test('email 樣式不被誤判為提及', () {
      expect(
        _run('contact foo@example.com please'),
        'contact foo@example.com please',
      );
    });

    test('HTML 區塊內的提及也轉成連結', () {
      expect(
        _run('<sub>thanks @GoneTone</sub>'),
        '<sub>thanks <a href="https://github.com/GoneTone">@GoneTone</a></sub>',
      );
    });
  });

  group('linkifyGithubReferences — 不該動的情況', () {
    test('非 GitHub 網址維持原樣', () {
      const url = 'https://example.com/archives/97';
      expect(_run(_auto(url)), _auto(url));
    });

    test('自訂文字的連結（含 HTML 屬性內的本 repo 網址）維持原樣', () {
      const html =
          '<a href="$base/issues/92">see issue</a>'
          '<img src="$base/pull/70.png" alt="x">';
      expect(_run(html), html);
    });

    test('已有連結內的提及不再被包一層', () {
      const html = '<a href="https://github.com/GoneTone">@GoneTone</a>';
      expect(_run(html), html);
    });

    test('code／pre 內的提及與網址維持原樣', () {
      const html = '<code>@Override</code><pre>@GoneTone $base/pull/70</pre>';
      expect(_run(html), html);
    });
  });

  group('linkifyGithubReferences — 組合', () {
    test('同一行的提及與 PR 連結皆正確轉換', () {
      expect(
        _run('<li>feat by @GoneTone in ${_auto('$base/pull/70')}</li>'),
        '<li>feat by <a href="https://github.com/GoneTone">@GoneTone</a> '
        'in <a href="$base/pull/70">#70</a></li>',
      );
    });
  });
}
