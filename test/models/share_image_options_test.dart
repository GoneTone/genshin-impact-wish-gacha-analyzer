import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/share_image_options.dart';

void main() {
  test('預設：深色 + 不顯示完整 UID', () {
    const o = ShareImageOptions();
    expect(o.brightness, Brightness.dark);
    expect(o.showFullUid, isFalse);
  });

  test('可指定 brightness 與 showFullUid', () {
    const o = ShareImageOptions(
      brightness: Brightness.light,
      showFullUid: true,
    );
    expect(o.brightness, Brightness.light);
    expect(o.showFullUid, isTrue);
  });

  test('ShareImageOptions equality: 同值相等且 hashCode 相同', () {
    final a = ShareImageOptions(
      brightness: Brightness.light,
      showFullUid: true,
    );
    final b = ShareImageOptions(
      brightness: Brightness.light,
      showFullUid: true,
    );
    expect(identical(a, b), isFalse);
    expect(a, equals(b));
    expect(a.hashCode, b.hashCode);
  });

  test('ShareImageOptions equality: showFullUid 不同則不相等', () {
    final a = ShareImageOptions(
      brightness: Brightness.light,
      showFullUid: true,
    );
    final b = ShareImageOptions(brightness: Brightness.light);
    expect(a, isNot(equals(b)));
  });

  test('ShareImageOptions 可作為 Map key', () {
    final key = ShareImageOptions(
      brightness: Brightness.light,
      showFullUid: true,
    );
    final map = {key: 1};
    expect(
      map[ShareImageOptions(brightness: Brightness.light, showFullUid: true)],
      1,
    );
  });
}
