import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/play_review.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/review_prompt.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_progress.dart';

/// 記錄呼叫次數、行為可設定的 [ReviewGateway] 替身。
class _FakeGateway implements ReviewGateway {
  /// 建立替身，[installedAt] 為回報的安裝時間。
  _FakeGateway(this.installedAt);

  /// 回報的安裝時間。
  final DateTime installedAt;

  /// [isAvailable] 的回傳值。
  bool available = true;

  /// [requestReview] 是否拋出例外。
  bool throwOnRequest = false;

  /// [requestReview] 被呼叫的次數。
  int requests = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async {
    requests++;
    if (throwOnRequest) throw StateError('review failed');
  }

  @override
  Future<void> openStoreListing() async {}

  @override
  Future<DateTime?> installTime() async => installedAt;
}

void main() {
  final now = DateTime.utc(2026, 12, 4);
  late _FakeGateway gateway;

  /// 建立固定時間的 [ReviewPrompt]。
  ReviewPrompt prompt({bool isAndroid = true}) =>
      ReviewPrompt(gateway: gateway, isAndroid: isAndroid, now: () => now);

  /// 建立完成狀態，預設為成功的祈願紀錄更新。
  UpdateCompleted done({
    bool fromRecordUpdate = true,
    List<String> failedBanners = const [],
  }) => UpdateCompleted(
    totalNewRecords: 1,
    failedBanners: failedBanners,
    updatedAt: now,
    hoYoWikiImagesDownloaded: 0,
    fromRecordUpdate: fromRecordUpdate,
  );

  /// 讀取目前的計次。
  Future<int?> count() async =>
      (await SharedPreferences.getInstance()).getInt('pref.reviewSuccessCount');

  /// 讀取上次請求時間。
  Future<int?> lastAt() async => (await SharedPreferences.getInstance()).getInt(
    'pref.reviewLastRequestAt',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    gateway = _FakeGateway(now.subtract(const Duration(days: 4)));
  });

  test('non-Android: no count, no request', () async {
    final p = prompt(isAndroid: false);
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    expect(await count(), isNull);
    expect(gateway.requests, 0);
  });

  test('not fromRecordUpdate: not counted', () async {
    await prompt().onUpdateDialogClosed(
      done(fromRecordUpdate: false),
      otherDialogOpen: false,
    );
    expect(await count(), isNull);
  });

  test('failedBanners non-empty: not counted', () async {
    await prompt().onUpdateDialogClosed(
      done(failedBanners: ['1']),
      otherDialogOpen: false,
    );
    expect(await count(), isNull);
  });

  /// 建立匯入完成狀態。
  UpdateCompleted imported({
    int added = 1,
    List<String> failedUids = const [],
  }) => UpdateCompleted(
    totalNewRecords: 0,
    failedBanners: const [],
    updatedAt: now,
    hoYoWikiImagesDownloaded: 0,
    importSummary: ImportResult(
      successAccounts: 1,
      addedRecords: added,
      duplicateRecords: 0,
      failedUids: failedUids,
    ),
  );

  test('import with new records: counted', () async {
    final p = prompt();
    await p.onUpdateDialogClosed(imported(), otherDialogOpen: false);
    await p.onUpdateDialogClosed(imported(), otherDialogOpen: false);
    expect(await count(), 2);
    expect(gateway.requests, 1);
  });

  test('import without new records: not counted', () async {
    await prompt().onUpdateDialogClosed(
      imported(added: 0),
      otherDialogOpen: false,
    );
    expect(await count(), isNull);
  });

  test('import with failed accounts: not counted', () async {
    await prompt().onUpdateDialogClosed(
      imported(failedUids: ['1']),
      otherDialogOpen: false,
    );
    expect(await count(), isNull);
  });

  test('first success: count 1, no request', () async {
    await prompt().onUpdateDialogClosed(done(), otherDialogOpen: false);
    expect(await count(), 1);
    expect(gateway.requests, 0);
  });

  test('second success: requests once and stores lastRequestAt', () async {
    final p = prompt();
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    expect(await count(), 2);
    expect(gateway.requests, 1);
    expect(await lastAt(), now.millisecondsSinceEpoch);
  });

  test('third success right after: no request (90-day interval)', () async {
    final p = prompt();
    for (var i = 0; i < 3; i++) {
      await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    }
    expect(await count(), 3);
    expect(gateway.requests, 1);
  });

  test('otherDialogOpen: counted but no request', () async {
    final p = prompt();
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await p.onUpdateDialogClosed(done(), otherDialogOpen: true);
    expect(await count(), 2);
    expect(gateway.requests, 0);
    expect(await lastAt(), isNull);
  });

  test('isAvailable false: no request, lastRequestAt not stored', () async {
    gateway.available = false;
    final p = prompt();
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    expect(gateway.requests, 0);
    expect(await lastAt(), isNull);
  });

  test('cloud sync pulls count toward the same threshold', () async {
    final p = prompt();
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await p.onCloudSyncPulledRecords(blockedReason: null);
    expect(await count(), 2);
    expect(gateway.requests, 1);
    expect(await lastAt(), now.millisecondsSinceEpoch);
  });

  test('cloud sync pull blocked: counted but no request', () async {
    final p = prompt();
    await p.onCloudSyncPulledRecords(blockedReason: null);
    await p.onCloudSyncPulledRecords(blockedReason: 'app in background');
    expect(await count(), 2);
    expect(gateway.requests, 0);
    expect(await lastAt(), isNull);
  });

  test('cloud sync pull on non-Android: not counted', () async {
    final p = prompt(isAndroid: false);
    await p.onCloudSyncPulledRecords(blockedReason: null);
    expect(await count(), isNull);
  });

  test('requestReview throws: completes normally', () async {
    gateway.throwOnRequest = true;
    final p = prompt();
    await p.onUpdateDialogClosed(done(), otherDialogOpen: false);
    await expectLater(
      p.onUpdateDialogClosed(done(), otherDialogOpen: false),
      completes,
    );
    expect(gateway.requests, 1);
    expect(await lastAt(), isNull);
  });
}
