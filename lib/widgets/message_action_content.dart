import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

/// SnackBar 風格的「訊息＋動作按鈕」排版（底部更新狀態列使用）：放得下就同一行
/// （文字靠起點、按鈕靠末端並垂直置中），放不下時按鈕換到下一行靠末端、訊息仍靠起點；按鈕文字可換行，
/// 不會像 [SnackBarAction] 在窄螢幕溢出。
///
/// 按鈕只呼叫 [onPressed]；按下後要不要收起所在的容器由呼叫端決定。
class MessageActionContent extends StatelessWidget {
  /// 建立排版；按下按鈕時呼叫 [onPressed]。
  const MessageActionContent({
    super.key,
    required this.message,
    required this.actionLabel,
    required this.onPressed,
  });

  /// 左側（或上方）的訊息文字。
  final String message;

  /// 動作按鈕文字。
  final String actionLabel;

  /// 按下按鈕後執行的動作。
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _MessageActionLayout(
      textDirection: Directionality.of(context),
      children: [
        Text(message),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor:
                theme.snackBarTheme.actionTextColor ??
                theme.colorScheme.inversePrimary,
          ),
          onPressed: onPressed,
          child: Text(actionLabel, textAlign: TextAlign.end),
        ),
      ],
    );
  }
}

/// 兩個子元件（訊息、按鈕）的版面：同一行放得下就並排，否則按鈕換行靠末端。
class _MessageActionLayout extends MultiChildRenderObjectWidget {
  /// 建立版面；[children] 依序為訊息、按鈕。
  const _MessageActionLayout({
    required this.textDirection,
    required super.children,
  });

  /// 決定「起點／末端」是左還是右。
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMessageActionLayout(textDirection);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMessageActionLayout renderObject,
  ) => renderObject.textDirection = textDirection;
}

/// 子元件的 parentData：只需要位置。
class _MessageActionParentData extends ContainerBoxParentData<RenderBox> {}

/// [_MessageActionLayout] 的 render object。
class _RenderMessageActionLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MessageActionParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MessageActionParentData> {
  /// 建立 render object。
  _RenderMessageActionLayout(this._textDirection);

  /// 並排時訊息與按鈕的最小間距。
  static const double _gap = 8;

  /// 換行時訊息與按鈕的垂直間距。
  static const double _rowSpacing = 4;

  /// 排版用的文字方向，決定按鈕靠哪一側。
  TextDirection _textDirection;

  /// 目前的文字方向。
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MessageActionParentData) {
      child.parentData = _MessageActionParentData();
    }
  }

  @override
  void performLayout() {
    final message = firstChild!;
    final button = childAfter(message)!;
    final maxWidth = constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: maxWidth);
    message.layout(loose, parentUsesSize: true);
    button.layout(loose, parentUsesSize: true);
    final sameRow = message.size.width + _gap + button.size.width <= maxWidth;
    final ltr = _textDirection == TextDirection.ltr;
    double xStart(RenderBox c) => 0;
    double xEnd(RenderBox c) => maxWidth - c.size.width;
    final startX = ltr ? xStart : xEnd;
    final endX = ltr ? xEnd : xStart;
    final double height;
    if (sameRow) {
      height = message.size.height > button.size.height
          ? message.size.height
          : button.size.height;
      _place(message, startX(message), (height - message.size.height) / 2);
      _place(button, endX(button), (height - button.size.height) / 2);
    } else {
      _place(message, startX(message), 0);
      final buttonY = message.size.height + _rowSpacing;
      _place(button, endX(button), buttonY);
      height = buttonY + button.size.height;
    }
    size = constraints.constrain(Size(maxWidth, height));
  }

  /// 設定 [child] 的位置。
  void _place(RenderBox child, double x, double y) {
    (child.parentData! as _MessageActionParentData).offset = Offset(x, y);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
