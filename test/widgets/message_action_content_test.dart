import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/message_action_content.dart';

/// 在指定視窗大小與字體縮放下顯示含 [MessageActionContent] 的 SnackBar。
Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
  required String message,
  required String actionLabel,
  VoidCallback? onPressed,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                persist: true,
                content: MessageActionContent(
                  message: message,
                  actionLabel: actionLabel,
                  onPressed: onPressed ?? () {},
                ),
              ),
            ),
            child: const Text('show'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('show'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('fits on one row: button right of text, vertically centered', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(800, 600),
      message: '新版本已下載完成',
      actionLabel: '安裝並重新啟動',
    );
    final text = tester.getRect(find.text('新版本已下載完成'));
    final button = tester.getRect(
      find.descendant(
        of: find.byType(MessageActionContent),
        matching: find.byType(TextButton),
      ),
    );
    final bar = tester.getRect(find.byType(MessageActionContent));
    expect((button.center.dy - text.center.dy).abs(), lessThan(2));
    expect(button.left, greaterThan(text.right));
    expect((button.right - bar.right).abs(), lessThan(2));
  });

  testWidgets(
    'wraps the button to the next row, right-aligned, when too long',
    (tester) async {
      await _pump(
        tester,
        size: const Size(320, 640),
        textScale: 1.3,
        message: 'Das Update wurde heruntergeladen',
        actionLabel: 'Installieren und neu starten',
      );
      final text = tester.getRect(
        find.text('Das Update wurde heruntergeladen'),
      );
      final button = tester.getRect(
        find.descendant(
          of: find.byType(MessageActionContent),
          matching: find.byType(TextButton),
        ),
      );
      final bar = tester.getRect(find.byType(MessageActionContent));
      expect(button.top, greaterThanOrEqualTo(text.bottom));
      expect((text.left - bar.left).abs(), lessThan(2));
      expect((button.right - bar.right).abs(), lessThan(2));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('keeps a very long button label inside the bar', (tester) async {
    await _pump(
      tester,
      size: const Size(320, 640),
      textScale: 1.3,
      message: 'Update',
      actionLabel:
          'Installieren und danach die Anwendung vollständig neu starten lassen',
    );
    final button = tester.getRect(
      find.descendant(
        of: find.byType(MessageActionContent),
        matching: find.byType(TextButton),
      ),
    );
    final bar = tester.getRect(find.byType(MessageActionContent));
    expect(tester.takeException(), isNull);
    expect(button.left, greaterThanOrEqualTo(bar.left - 0.5));
    expect(button.right, lessThanOrEqualTo(bar.right + 0.5));
  });

  testWidgets('tap only calls onPressed; closing a snackbar is the caller\'s '
      'job', (tester) async {
    var pressed = 0;
    await _pump(
      tester,
      size: const Size(800, 600),
      message: 'm',
      actionLabel: 'go',
      onPressed: () => pressed++,
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(pressed, 1);
    // 底部狀態列也用這個排版，按鈕不能去關掉別處的 SnackBar。
    expect(find.byType(MessageActionContent), findsOneWidget);
  });
}
