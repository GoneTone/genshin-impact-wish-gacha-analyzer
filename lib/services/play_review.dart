import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// 請求評分前至少要成功更新祈願紀錄的次數。
const kReviewMinSuccessCount = 2;

/// 請求評分前至少要安裝的時間。
const kReviewMinInstallAge = Duration(days: 3);

/// 兩次請求評分之間至少間隔的時間。
const kReviewMinInterval = Duration(days: 90);

/// 是否符合請求 Play 評分視窗的門檻；[installTime] 未知時一律不請求。
bool shouldRequestReview({
  required int successCount,
  required DateTime? installTime,
  required DateTime? lastRequestAt,
  required DateTime now,
}) {
  if (successCount < kReviewMinSuccessCount || installTime == null) {
    return false;
  }
  if (now.difference(installTime) < kReviewMinInstallAge) return false;
  return lastRequestAt == null ||
      now.difference(lastRequestAt) >= kReviewMinInterval;
}

/// Play 應用程式內評分與安裝時間的最小介面（測試替換用）。
abstract class ReviewGateway {
  /// 目前裝置能否使用 Play 應用程式內評分。
  Future<bool> isAvailable();

  /// 請 Play 顯示評分視窗；是否真的顯示由 Play 決定，不會回報結果。
  Future<void> requestReview();

  /// 開啟 Play 商店上本 App 的頁面。
  Future<void> openStoreListing();

  /// App 第一次安裝的時間；平台不提供時為 null。
  Future<DateTime?> installTime();
}

/// 以 `in_app_review` 與 `package_info_plus` 實作的 [ReviewGateway]。
class InAppReviewGateway implements ReviewGateway {
  @override
  Future<bool> isAvailable() => InAppReview.instance.isAvailable();

  @override
  Future<void> requestReview() => InAppReview.instance.requestReview();

  @override
  Future<void> openStoreListing() => InAppReview.instance.openStoreListing();

  @override
  Future<DateTime?> installTime() async =>
      (await PackageInfo.fromPlatform()).installTime;
}

/// [ReviewGateway] 的 provider；測試 override 成 fake。
final reviewGatewayProvider = Provider<ReviewGateway>(
  (ref) => InAppReviewGateway(),
);
