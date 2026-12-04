import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// [showConfirmTypeDialogWithCheckbox] 的結果。
class ConfirmTypeResult {
  /// 建立 [ConfirmTypeResult]。
  const ConfirmTypeResult({
    required this.confirmed,
    required this.checkboxChecked,
  });

  /// 使用者是否按下確認（打字閘通過）。
  final bool confirmed;

  /// 附加 checkbox 是否勾選。
  final bool checkboxChecked;
}

/// 顯示一個要求使用者打字確認的 dialog。
/// 回傳值：true = 確認 / false = 取消 / null = 系統 dismiss。
Future<bool?> showConfirmTypeDialog({
  required BuildContext context,
  required String title,
  required String body,
  required String expectedText,
  required String cancelLabel,
  required String confirmLabel,
  required IconData confirmIcon,
}) async {
  final result = await showDialog<ConfirmTypeResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ConfirmDialog(
      title: title,
      body: body,
      expectedText: expectedText,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      confirmIcon: confirmIcon,
      checkboxLabel: null,
    ),
  );
  return result?.confirmed;
}

/// 顯示帶附加 checkbox 的打字確認 dialog。
/// 回傳 null = 系統 dismiss；否則見 [ConfirmTypeResult]。
Future<ConfirmTypeResult?> showConfirmTypeDialogWithCheckbox({
  required BuildContext context,
  required String title,
  required String body,
  required String expectedText,
  required String cancelLabel,
  required String confirmLabel,
  required IconData confirmIcon,
  required String checkboxLabel,
}) {
  return showDialog<ConfirmTypeResult>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _ConfirmDialog(
      title: title,
      body: body,
      expectedText: expectedText,
      cancelLabel: cancelLabel,
      confirmLabel: confirmLabel,
      confirmIcon: confirmIcon,
      checkboxLabel: checkboxLabel,
    ),
  );
}

/// 顯示一個一般確認 dialog（無打字閘）。
/// 回傳值：true = 確認 / false = 取消 / null = 系統 dismiss。
/// [isDanger] 為 true 時確認鍵用 danger 紅；false 時用預設（中性）配色。
/// [warning] 非 null 時在內文下方多一塊警告色區塊。
Future<bool?> showConfirmDialog({
  required BuildContext context,
  required String title,
  required String body,
  required String cancelLabel,
  required String confirmLabel,
  IconData? confirmIcon,
  bool isDanger = false,
  String? warning,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      final tokens = Theme.of(ctx).gacha;
      return AppDialog(
        scrollable: true,
        title: Text(title),
        content: warning == null
            ? Text(body)
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(body),
                  const SizedBox(height: AppSpacing.m),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.m),
                    decoration: BoxDecoration(
                      color: tokens.stateWarning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Text(
                      warning,
                      style: TextStyle(color: tokens.stateWarning),
                    ),
                  ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(cancelLabel),
          ),
          FilledButton(
            style: isDanger
                ? FilledButton.styleFrom(
                    backgroundColor: tokens.stateDanger,
                    foregroundColor: Colors.white,
                  )
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: confirmIcon == null
                ? Text(confirmLabel)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(confirmIcon, size: 18),
                      const SizedBox(width: 8),
                      Text(confirmLabel),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// 打字確認 dialog 的實作 widget。
class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.body,
    required this.expectedText,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.confirmIcon,
    required this.checkboxLabel,
  });

  /// dialog 標題文字。
  final String title;

  /// 說明文字，描述此操作的後果。
  final String body;

  /// 使用者必須完整打出的確認字串（通常為 UID）。
  final String expectedText;

  /// 取消按鈕標籤。
  final String cancelLabel;

  /// 確認按鈕標籤。
  final String confirmLabel;

  /// 確認按鈕前置圖示。
  final IconData confirmIcon;

  /// 附加 checkbox 的標籤；null 代表不顯示 checkbox。
  final String? checkboxLabel;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

/// State for [_ConfirmDialog]; 管理打字確認 TextField 的 controller。
class _ConfirmDialogState extends State<_ConfirmDialog> {
  /// 確認字串輸入欄的 controller；內容與 [_ConfirmDialog.expectedText] 比對。
  final _ctrl = TextEditingController();

  /// 附加 checkbox 目前是否勾選。
  bool _checked = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    final matches = _ctrl.text == widget.expectedText;
    return AppDialog(
      // size 預設 sm，符合短訊息語意，不必顯式傳。
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.body),
          const SizedBox(height: AppSpacing.l),
          TextField(
            controller: _ctrl,
            autofocus: true,
            // 手機橫向會改在全螢幕輸入頁打字，看不到對話框的說明，提示要輸入的內容。
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              hintText: widget.expectedText,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (widget.checkboxLabel != null) ...[
            const SizedBox(height: AppSpacing.m),
            // CheckboxListTile 不開放 horizontalTitleGap，預設 16dp 加上
            // Checkbox 自身留白會讓勾選框與文字離太開，用 ListTileTheme 歸零。
            ListTileTheme(
              data: const ListTileThemeData(horizontalTitleGap: 0),
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: Text(widget.checkboxLabel!),
                value: _checked,
                onChanged: (v) => setState(() => _checked = v ?? false),
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(
            const ConfirmTypeResult(confirmed: false, checkboxChecked: false),
          ),
          icon: const Icon(Icons.close, size: 18),
          label: Text(widget.cancelLabel),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: tokens.stateDanger,
            foregroundColor: Colors.white,
          ),
          onPressed: matches
              ? () => Navigator.of(context).pop(
                  ConfirmTypeResult(confirmed: true, checkboxChecked: _checked),
                )
              : null,
          icon: Icon(widget.confirmIcon, size: 18),
          label: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
