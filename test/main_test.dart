import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/main.dart';

void main() {
  group('restoreProxyBeforeClose', () {
    late List<LogRecord> records;

    setUp(() {
      records = [];
      Logger.root.level = Level.ALL;
      Logger.root.onRecord.listen(records.add);
    });

    tearDown(() => Logger.root.clearListeners());

    test('restores the proxy before allowing the close', () async {
      final calls = <String>[];
      await restoreProxyBeforeClose(
        allowClose: () => calls.add('allowClose'),
        cleanup: () async {
          calls.add('cleanup');
          return true;
        },
      );

      expect(calls, ['cleanup', 'allowClose']);
      expect(
        records.map((r) => r.message),
        contains('cleanup_stale_proxy: stale proxy detected and reset'),
      );
    });

    test('still allows the close when cleanup fails', () async {
      var allowed = false;
      await restoreProxyBeforeClose(
        allowClose: () => allowed = true,
        cleanup: () => Future.error(StateError('registry locked')),
      );

      expect(allowed, isTrue);
      expect(
        records.where((r) => r.level == Level.WARNING).map((r) => r.message),
        contains('cleanup_stale_proxy failed'),
      );
    });
  });
}
