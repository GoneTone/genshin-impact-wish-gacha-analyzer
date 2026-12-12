import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/windows_single_instance.dart';

void main() {
  group('singleInstanceFallbackReason', () {
    test('returns the reason passed by the Windows runner', () {
      expect(
        singleInstanceFallbackReason(['--single-instance-fallback=no-window']),
        'no-window',
      );
      expect(
        singleInstanceFallbackReason([
          '--other',
          '--single-instance-fallback=hidden-timeout',
        ]),
        'hidden-timeout',
      );
    });

    test('returns null when the runner did not fall back', () {
      expect(singleInstanceFallbackReason(const []), isNull);
      expect(singleInstanceFallbackReason(['--other=1']), isNull);
      expect(
        singleInstanceFallbackReason(['--single-instance-fallback=']),
        isNull,
      );
    });
  });
}
