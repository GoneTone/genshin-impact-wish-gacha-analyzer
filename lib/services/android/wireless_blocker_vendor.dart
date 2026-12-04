import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/android/log_access_platform.dart';

/// 已知會用自家安全功能擋住無線偵錯的廠牌。
enum WirelessBlockerVendor {
  /// 三星「自動封鎖程式」會讓無線偵錯的開關變灰。
  samsung,
}

/// 依 `Build.MANUFACTURER` 判斷是否為 [WirelessBlockerVendor]；不是已知廠牌回 null。
WirelessBlockerVendor? wirelessBlockerVendorOf(String manufacturer) =>
    switch (manufacturer.trim().toLowerCase()) {
      'samsung' => WirelessBlockerVendor.samsung,
      _ => null,
    };

/// 這台裝置的 [WirelessBlockerVendor]，只讀一次廠牌；是已知廠牌時記一筆 log。
final wirelessBlockerVendorProvider = FutureProvider<WirelessBlockerVendor?>((
  ref,
) async {
  final raw = await ref.read(logAccessPlatformProvider).manufacturer();
  final vendor = wirelessBlockerVendorOf(raw);
  if (vendor != null) {
    Logger(
      'capture.android',
    ).info('wireless blocker vendor=${vendor.name} manufacturer=$raw');
  }
  return vendor;
});

/// 是否顯示三星「自動封鎖程式」提示；廠牌還沒讀到或不是三星時為 false。
final showSamsungAutoBlockerHintProvider = Provider<bool>(
  (ref) =>
      ref.watch(wirelessBlockerVendorProvider).value ==
      WirelessBlockerVendor.samsung,
);
