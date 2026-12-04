import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/play_review.dart';

void main() {
  final now = DateTime.utc(2026, 12, 4);
  final installedLongEnough = now.subtract(const Duration(days: 3));

  /// 以「三個門檻都剛好達標」為基準，覆寫單一參數後判斷。
  bool check({
    int successCount = 2,
    DateTime? installTime,
    bool noInstallTime = false,
    DateTime? lastRequestAt,
  }) => shouldRequestReview(
    successCount: successCount,
    installTime: noInstallTime ? null : (installTime ?? installedLongEnough),
    lastRequestAt: lastRequestAt,
    now: now,
  );

  test('all thresholds met → true', () {
    expect(check(), isTrue);
  });

  test('successCount 1 → false', () {
    expect(check(successCount: 1), isFalse);
  });

  test('installed 3 days minus 1 minute ago → false', () {
    expect(
      check(installTime: installedLongEnough.add(const Duration(minutes: 1))),
      isFalse,
    );
  });

  test('installTime null → false', () {
    expect(check(noInstallTime: true), isFalse);
  });

  test('last request 90 days minus 1 minute ago → false', () {
    expect(
      check(
        lastRequestAt: now
            .subtract(const Duration(days: 90))
            .add(const Duration(minutes: 1)),
      ),
      isFalse,
    );
  });

  test('last request exactly 90 days ago → true', () {
    expect(
      check(lastRequestAt: now.subtract(const Duration(days: 90))),
      isTrue,
    );
  });
}
