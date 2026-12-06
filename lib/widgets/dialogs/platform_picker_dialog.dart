import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/platform_import.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';

/// 顯示平台選擇對話框；單選導覽式：點一列即回傳該 [PlatformImporter]，取消回 null。
Future<PlatformImporter?> showPlatformPickerDialog({
  required BuildContext context,
}) {
  return showDialog<PlatformImporter>(
    context: context,
    builder: (_) => const _PlatformPickerDialog(),
  );
}

/// 平台選擇 dialog 的實作 widget。
class _PlatformPickerDialog extends StatelessWidget {
  const _PlatformPickerDialog();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppDialog(
      size: AppDialogSize.sm,
      title: Text(l.platformPickerTitle),
      content: ListView(
        shrinkWrap: true,
        children: [
          for (final importer in kPlatformImporters)
            ListTile(
              leading: Image.asset(importer.iconAsset, width: 32, height: 32),
              title: Text(importer.displayName(l)),
              subtitle: switch (importer.subtitle(l)) {
                final s? => Text(s),
                _ => null,
              },
              onTap: () => Navigator.of(context).pop(importer),
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                // 圖示放進同一段文字，長語言換行時才不會獨佔一行。
                Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Icon(
                            Icons.help_outline,
                            size: 18,
                            color: muted,
                          ),
                        ),
                      ),
                      TextSpan(text: l.platformPickerRequestHint),
                    ],
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
                TextButton.icon(
                  onPressed: () =>
                      openExternalUrl(Uri.parse(AppRepo.newIssueUrl)),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: Text(l.platformPickerRequestLink),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close, size: 18),
          label: Text(l.actionCancel),
        ),
      ],
    );
  }
}
