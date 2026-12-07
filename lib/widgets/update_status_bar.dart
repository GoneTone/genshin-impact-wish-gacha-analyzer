import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/play_update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/message_action_content.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/update_download_progress.dart';

/// 本 App 的 Google Play 商店頁；Android 無法在軟體內更新時的退路。
final _playStoreUri = Uri.parse(
  'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha',
);

/// GitHub 上最新版的 release 頁；Windows 無法在軟體內更新時的退路。
final _githubLatestReleaseUri = Uri.parse(
  '${AppRepo.githubUrl}/releases/latest',
);

/// 新版下載中／已下載／無法在軟體內更新時，app shell 內容欄最底部的狀態列（Android 與 Windows 共用）。
///
/// 外觀沿用 SnackBar（反色背景），但佔版面高度、不疊在內容上；idle 不佔任何高度。
/// 失敗提示一直留著，直到使用者按動作按鈕、按關閉，或再次開始更新。
class UpdateStatusBar extends ConsumerWidget {
  /// 建立 [UpdateStatusBar]。
  const UpdateStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final android = ref.watch(isAndroidProvider);
    final phase = ref.watch(updateDownloadPhaseProvider);
    // 兩個 notifier 都在改變階段前設好 tag，跟著階段重建就會讀到對的版本。
    final tag = android
        ? ref.watch(playUpdateDownloadProvider.notifier).tag
        : ref.watch(windowsUpdateProvider.notifier).tag;
    void dismissFailure() => android
        ? ref.read(playUpdateDownloadProvider.notifier).dismissFailure()
        : ref.read(windowsUpdateProvider.notifier).dismissFailure();
    // 按鈕自帶內距，末端少留一點，跟 SnackBar 的動作按鈕位置一致。
    const actionPadding = EdgeInsetsDirectional.fromSTEB(
      AppSpacing.l,
      AppSpacing.xs,
      AppSpacing.s,
      AppSpacing.xs,
    );
    final Widget? content = switch (phase) {
      UpdateDownloadPhase.downloading => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.m,
        ),
        child: UpdateDownloadProgressBar(
          message: tag == null
              ? l.updateDownloadingMessage
              : l.updateDownloadingVersionMessage(tag),
        ),
      ),
      UpdateDownloadPhase.downloaded => Padding(
        padding: actionPadding,
        child: MessageActionContent(
          message: tag == null
              ? l.updateDownloadedMessage
              : l.updateDownloadedVersionMessage(tag),
          actionLabel: android
              ? l.updateRestartAction
              : l.updateInstallRestartAction,
          onPressed: () => android
              ? ref.read(playUpdateDownloadProvider.notifier).install()
              : ref.read(windowsUpdateProvider.notifier).install(),
        ),
      ),
      UpdateDownloadPhase.failed => Padding(
        padding: actionPadding,
        child: Row(
          // 換行時關閉鈕留在訊息那一行，不夾在訊息與動作按鈕之間。
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              // 單行時跟 48dp 的關閉鈕垂直置中；桌面的緊湊密度下動作按鈕比 48dp 矮。
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: MessageActionContent(
                    message: android
                        ? l.updateInAppUnavailable
                        : l.updateInAppUnavailableWindows,
                    actionLabel: android
                        ? l.updateOpenPlayStore
                        : l.updateOpenGitHub,
                    onPressed: () {
                      dismissFailure();
                      openExternalUrl(
                        android ? _playStoreUri : _githubLatestReleaseUri,
                      );
                    },
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              color: theme.colorScheme.onInverseSurface,
              // 桌面的緊湊密度會把按鈕縮到 48dp 以下。
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              onPressed: dismissFailure,
            ),
          ],
        ),
      ),
      UpdateDownloadPhase.idle => null,
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: content == null
          ? const SizedBox.shrink()
          : Semantics(
              container: true,
              liveRegion: true,
              child: Material(
                color: theme.colorScheme.inverseSurface,
                textStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onInverseSurface,
                ),
                // 手機橫向沒有頁尾，要自己避開手勢列；有頁尾時 app shell 已替狀態列拿掉底部安全區。
                child: SafeArea(top: false, child: content),
              ),
            ),
    );
  }
}
