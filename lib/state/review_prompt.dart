import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/play_review.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_progress.dart';

/// [done] 是否算一次成功的祈願紀錄更新或匯入（不含補圖、更新物品資料等流程，也不含部分卡池失敗）。
///
/// 匯入（含本軟體備份與第三方平台）只在帶進新紀錄且沒有帳號失敗時才算。
bool countsAsSuccessfulUpdate(UpdateCompleted done) =>
    switch (done.importSummary) {
      final summary? => summary.addedRecords > 0 && summary.failedUids.isEmpty,
      null => done.fromRecordUpdate && done.failedBanners.isEmpty,
    };

/// 依成功更新次數決定何時請求 Play 評分視窗，並提供開啟商店頁的入口（只限 Android）。
class ReviewPrompt {
  /// 建立 [ReviewPrompt]；[now] 預設為目前的 UTC 時間（測試可替換）。
  ReviewPrompt({
    required ReviewGateway gateway,
    required bool isAndroid,
    DateTime Function()? now,
  }) : _gateway = gateway,
       _isAndroid = isAndroid,
       _now = now ?? (() => DateTime.now().toUtc());

  /// SharedPreferences key：成功更新祈願紀錄的累計次數。
  static const _kSuccessCount = 'pref.reviewSuccessCount';

  /// SharedPreferences key：上次請求評分的時間（UTC millisecondsSinceEpoch）。
  static const _kLastRequestAt = 'pref.reviewLastRequestAt';

  /// 本類別的 logger。
  static final _log = Logger('app.review');

  /// Play 評分介面。
  final ReviewGateway _gateway;

  /// 是否在 Android 上執行。
  final bool _isAndroid;

  /// 取得目前時間。
  final DateTime Function() _now;

  /// 更新完成對話框關閉時呼叫：成功更新就計次，符合門檻且沒有其他對話框時請求評分視窗。
  Future<void> onUpdateDialogClosed(
    UpdateCompleted done, {
    required bool otherDialogOpen,
  }) async {
    if (!countsAsSuccessfulUpdate(done)) return;
    await _countAndMaybeRequest(
      source: done.importSummary == null ? 'update' : 'import',
      blockedReason: otherDialogOpen ? 'another dialog is open' : null,
    );
  }

  /// 雲端同步合併出新紀錄時呼叫（在電腦更新、手機只同步查看的使用者）：計次，
  /// [blockedReason] 為 null 且符合門檻時請求評分視窗。
  Future<void> onCloudSyncPulledRecords({required String? blockedReason}) =>
      _countAndMaybeRequest(source: 'cloudSync', blockedReason: blockedReason);

  /// 成功次數加一；[blockedReason] 為 null 且符合門檻時請求評分視窗。
  Future<void> _countAndMaybeRequest({
    required String source,
    required String? blockedReason,
  }) async {
    if (!_isAndroid) return;

    final prefs = await SharedPreferences.getInstance();
    final count = (prefs.getInt(_kSuccessCount) ?? 0) + 1;
    await prefs.setInt(_kSuccessCount, count);
    if (blockedReason != null) {
      _log.info('review skipped: $blockedReason, source=$source count=$count');
      return;
    }

    final now = _now();
    final installTime = await _gateway.installTime();
    final lastMs = prefs.getInt(_kLastRequestAt);
    final lastRequestAt = lastMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(lastMs, isUtc: true);
    final context =
        'source=$source count=$count '
        'installAgeDays=${installTime == null ? null : now.difference(installTime).inDays} '
        'sinceLastDays=${lastRequestAt == null ? null : now.difference(lastRequestAt).inDays}';
    if (!shouldRequestReview(
      successCount: count,
      installTime: installTime,
      lastRequestAt: lastRequestAt,
      now: now,
    )) {
      _log.info('review skipped: thresholds not met, $context');
      return;
    }

    try {
      if (!await _gateway.isAvailable()) {
        _log.info('review unavailable, $context');
        return;
      }
      // 先記錄再請求：請求途中 App 被終止時仍算請求過；拋出例外則在 catch 還原。
      await prefs.setInt(_kLastRequestAt, now.millisecondsSinceEpoch);
      await _gateway.requestReview();
      _log.info('review requested, $context');
    } catch (e, st) {
      // 請求失敗代表視窗沒有出現，還原請求時間，免得白白等 90 天。
      if (lastMs == null) {
        await prefs.remove(_kLastRequestAt);
      } else {
        await prefs.setInt(_kLastRequestAt, lastMs);
      }
      _log.warning('review request failed, $context', e, st);
    }
  }

  /// 開啟 Play 商店上本 App 的頁面；非 Android 不動作。
  Future<void> openStoreListing() async {
    if (!_isAndroid) return;
    try {
      await _gateway.openStoreListing();
      _log.info('store listing opened');
    } catch (e, st) {
      _log.warning('store listing open failed', e, st);
    }
  }
}

/// [ReviewPrompt] 的 provider；測試 override 成 fake。
final reviewPromptProvider = Provider<ReviewPrompt>(
  (ref) => ReviewPrompt(
    gateway: ref.watch(reviewGatewayProvider),
    isAndroid: ref.watch(isAndroidProvider),
  ),
);
