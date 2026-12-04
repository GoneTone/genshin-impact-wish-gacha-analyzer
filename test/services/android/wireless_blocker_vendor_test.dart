import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/android/log_access_platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/android/wireless_blocker_vendor.dart';

/// 回傳固定廠牌的平台替身。
class _Platform extends LogAccessPlatform {
  _Platform(this._manufacturer);

  /// 回傳的 `Build.MANUFACTURER`。
  final String _manufacturer;

  @override
  Future<String> manufacturer() async => _manufacturer;
}

/// 讀廠牌時丟出平台錯誤的替身。
class _ThrowingPlatform extends LogAccessPlatform {
  @override
  Future<String> manufacturer() async =>
      throw PlatformException(code: 'manufacturer');
}

void main() {
  test('samsung in any case or padding maps to samsung', () {
    for (final m in ['samsung', 'Samsung', 'SAMSUNG', ' samsung ']) {
      expect(wirelessBlockerVendorOf(m), WirelessBlockerVendor.samsung);
    }
  });

  test('other or empty manufacturers map to null', () {
    for (final m in ['Google', 'Xiaomi', 'OPPO', '']) {
      expect(wirelessBlockerVendorOf(m), isNull);
    }
  });

  for (final (manufacturer, vendor, show) in [
    ('samsung', WirelessBlockerVendor.samsung, true),
    ('Google', null, false),
    ('', null, false),
  ]) {
    test(
      'manufacturer "$manufacturer" resolves to $vendor, hint $show',
      () async {
        final container = ProviderContainer(
          overrides: [
            logAccessPlatformProvider.overrideWithValue(
              _Platform(manufacturer),
            ),
          ],
        );
        addTearDown(container.dispose);
        expect(container.read(showSamsungAutoBlockerHintProvider), isFalse);
        expect(
          await container.read(wirelessBlockerVendorProvider.future),
          vendor,
        );
        expect(container.read(showSamsungAutoBlockerHintProvider), show);
      },
    );
  }

  test('platform error hides the hint', () async {
    final container = ProviderContainer(
      // Riverpod 3 預設會自動重試失敗的 provider；關掉才看得到錯誤結果。
      retry: (_, _) => null,
      overrides: [
        logAccessPlatformProvider.overrideWithValue(_ThrowingPlatform()),
      ],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(wirelessBlockerVendorProvider.future),
      throwsA(isA<PlatformException>()),
    );
    expect(container.read(showSamsungAutoBlockerHintProvider), isFalse);
  });
}
