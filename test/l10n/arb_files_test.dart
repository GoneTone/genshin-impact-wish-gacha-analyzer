import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final files =
      Directory('lib/l10n')
          .listSync()
          .whereType<File>()
          .where((f) => RegExp(r'app_\w+\.arb$').hasMatch(f.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  /// 檔名（例如 `app_pt_BR.arb`）。
  String nameOf(File f) => f.uri.pathSegments.last;

  /// 讀入 ARB 的 JSON 內容。
  Map<String, dynamic> read(File f) =>
      jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;

  final template = read(File('lib/l10n/app_zh.arb'));

  /// [arb] 的字串鍵（不含 `@@locale` 與 `@` 註解）。
  Set<String> keysOf(Map<String, dynamic> arb) => {
    for (final key in arb.keys)
      if (!key.startsWith('@')) key,
  };
  for (final file in files) {
    test('${nameOf(file)} has exactly the template keys', () {
      final keys = keysOf(read(file));
      final expected = keysOf(template);
      expect(expected.difference(keys), isEmpty, reason: 'missing');
      expect(keys.difference(expected), isEmpty, reason: 'unknown');
    });
  }

  test('only app_zh.arb and app_en.arb carry @key annotations', () {
    final annotated = [
      for (final file in files)
        if (read(
          file,
        ).keys.any((key) => key.startsWith('@') && !key.startsWith('@@')))
          nameOf(file),
    ];
    expect(annotated, ['app_en.arb', 'app_zh.arb']);
  });

  for (final file in files) {
    test('${nameOf(file)} keeps every placeholder', () {
      final missing = <String>[];
      read(file).forEach((key, value) {
        if (key.startsWith('@') || value is! String) return;
        final meta = template['@$key'] as Map<String, dynamic>?;
        final names = (meta?['placeholders'] as Map<String, dynamic>?)?.keys;
        for (final name in names ?? const <String>[]) {
          if (!RegExp('\\{$name\\s*[,}]').hasMatch(value)) {
            missing.add('${nameOf(file)} / $key / $name');
          }
        }
      });
      expect(missing, isEmpty);
    });
  }
}
