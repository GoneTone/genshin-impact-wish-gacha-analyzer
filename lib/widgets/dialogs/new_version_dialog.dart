import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/app_release.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/play_update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/release_notes_content.dart';

/// 新版本通知 dialog，列出自上次版本以來的所有 release notes。
class NewVersionDialog extends ConsumerWidget {
  /// 建立 [NewVersionDialog]，需傳入要顯示的 release 列表。
  const NewVersionDialog({
    super.key,
    required this.releases,
    this.playTag,
    this.inAppInstall = false,
  });

  /// 需要顯示的 release 列表（最新版在前）。
  final List<AppRelease> releases;

  /// Android 由 Play 換算出的新版 tag；有值時優先於 [releases] 作為版本號。
  final String? playTag;

  /// Windows 是否在軟體內下載安裝；false 時主按鈕開 GitHub 的 release 頁。
  final bool inAppInstall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final tag = playTag ?? releases.first.tagName;
    final isAndroid = ref.watch(isAndroidProvider);
    final inApp = isAndroid || inAppInstall;

    return AppDialog(
      size: AppDialogSize.lg,
      scrollable: true,
      title: Row(
        children: [
          Icon(Icons.system_update, color: tokens.stateSuccess),
          const SizedBox(width: AppSpacing.s),
          Expanded(child: Text(l.updateTitle(tag))),
        ],
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Play 上的版本可能還沒發布說明，只有較舊版本的說明。
          if (releases.isEmpty ||
              (playTag != null && releases.first.tagName != playTag)) ...[
            Text(l.updateNotesUnavailable),
            if (releases.isNotEmpty) const SizedBox(height: AppSpacing.m),
          ],
          for (int i = 0; i < releases.length; i++) ...[
            ReleaseNotesContent(release: releases[i]),
            if (i < releases.length - 1) const SizedBox(height: AppSpacing.m),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await ref.read(appReleaseProvider.notifier).skipVersion(tag);
            if (context.mounted) Navigator.of(context).pop();
          },
          child: Text(l.updateButtonSkip),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.updateButtonLater),
        ),
        FilledButton.icon(
          icon: Icon(inApp ? Icons.system_update_alt : Icons.download),
          label: Text(inApp ? l.updateButtonUpdate : l.updateButtonDownload),
          onPressed: () async {
            // 已下載完卻沒裝（安裝失敗等）時，直接重試安裝。
            final downloaded =
                ref.read(updateDownloadPhaseProvider) ==
                UpdateDownloadPhase.downloaded;
            if (isAndroid) {
              final download = ref.read(playUpdateDownloadProvider.notifier);
              unawaited(
                downloaded ? download.install() : download.start(tag: playTag),
              );
            } else if (inAppInstall) {
              final download = ref.read(windowsUpdateProvider.notifier);
              unawaited(
                downloaded
                    ? download.install()
                    : download.start(releases.first),
              );
            } else {
              await openExternalUrl(Uri.parse(releases.first.htmlUrl));
            }
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
