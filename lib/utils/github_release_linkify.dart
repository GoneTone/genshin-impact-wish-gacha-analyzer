import 'package:html/dom.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';

/// 把 [s] 內的 regex 特殊字元跳脫，使其可安全嵌入 [RegExp] pattern 作為字面值。
String _escapeRegExp(String s) =>
    s.replaceAllMapped(RegExp(r'[.*+?^${}()|[\]\\]'), (m) => '\\${m[0]}');

/// 本專案 repo 網址前綴（已 regex 跳脫），供各連結 pattern 共用。
final String _repo = _escapeRegExp(AppRepo.githubUrl);

/// 比對本 repo PR 連結，捕捉群組 1 為 PR 編號。
final RegExp _prRe = RegExp('(?<![(<])$_repo/pull/(\\d+)');

/// 比對本 repo Issue 連結，捕捉群組 1 為 Issue 編號。
final RegExp _issueRe = RegExp('(?<![(<])$_repo/issues/(\\d+)');

/// 比對本 repo compare 連結，捕捉群組 1 為比較區間（例 `v1.0.0...v1.1.0`）。
final RegExp _compareRe = RegExp('(?<![(<])$_repo/compare/([^\\s)]+)');

/// 比對本 repo commit 連結，捕捉群組 1 為 7～40 碼 SHA。
final RegExp _commitRe = RegExp('(?<![(<])$_repo/commit/([0-9a-fA-F]{7,40})');

/// 比對 `@提及`：群組 1 為使用者名（GitHub 命名規則），群組 2 為可選的
/// `[bot]` 後綴。前置 negative lookbehind 擋掉 email／路徑樣式。
final RegExp _mentionRe = RegExp(
  r'(?<![A-Za-z0-9._%+@/\[-])@([A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)(\[bot\])?',
);

/// 依序比對 [_prRe]、[_issueRe]、[_compareRe]、[_commitRe]，回傳網址 [url] 的
/// 精簡顯示文字；整串不是本 repo 的這幾種連結時回傳 `null`。
String? _shortLabel(String url) {
  /// 只接受 [re] 從頭比對到尾的情況，避免 `/pull/70/files` 之類被誤縮。
  RegExpMatch? full(RegExp re) {
    final m = re.matchAsPrefix(url);
    return m != null && m.end == url.length ? m as RegExpMatch : null;
  }

  final pr = full(_prRe) ?? full(_issueRe);
  if (pr != null) return '#${pr[1]}';
  final compare = full(_compareRe);
  if (compare != null) return compare[1];
  final commit = full(_commitRe);
  if (commit != null) return commit[1]!.substring(0, 7);
  return null;
}

/// 連結精簡不處理的元素：已是連結、或程式碼內文要原樣呈現。
const Set<String> _skipTags = {'a', 'code', 'pre'};

/// 把 release notes HTML DOM [root] 內本專案的 GitHub 連結與 `@提及`，改寫成
/// 與 GitHub 網頁一致的精簡顯示樣式：PR/Issue → `#N`、compare → 比較區間、
/// commit → 前 7 碼短 SHA、`@user` → 使用者連結（`[bot]` → app 連結）。
///
/// 直接修改 [root]。網址只改寫「顯示文字即網址」的 `<a>`（Markdown 自動連結），
/// 自訂文字的連結與 HTML 屬性不動；`@提及` 只處理 `a`／`code`／`pre` 以外的文字。
void linkifyGithubReferences(Node root) {
  for (final node in root.nodes.toList()) {
    if (node is Element) {
      if (node.localName == 'a') {
        final href = node.attributes['href'];
        final label = href == null || node.text.trim() != href
            ? null
            : _shortLabel(href);
        if (label != null) node.text = label;
      } else if (!_skipTags.contains(node.localName)) {
        linkifyGithubReferences(node);
      }
    } else if (node is Text) {
      _linkifyMentions(node);
    }
  }
}

/// 把文字節點 [text] 內的 `@提及` 拆成文字與 `<a>` 節點。
void _linkifyMentions(Text text) {
  final data = text.data;
  final matches = _mentionRe.allMatches(data).toList();
  if (matches.isEmpty) return;
  final parent = text.parentNode!;
  var last = 0;
  for (final m in matches) {
    if (m.start > last) {
      parent.insertBefore(Text(data.substring(last, m.start)), text);
    }
    final name = m[1]!;
    final href = m[2] != null
        ? 'https://github.com/apps/$name'
        : 'https://github.com/$name';
    parent.insertBefore(
      Element.tag('a')
        ..attributes['href'] = href
        ..text = m[0],
      text,
    );
    last = m.end;
  }
  if (last < data.length) {
    parent.insertBefore(Text(data.substring(last)), text);
  }
  text.remove();
}
