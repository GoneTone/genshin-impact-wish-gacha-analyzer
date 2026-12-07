import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/state/update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';

/// 下載新版時底部狀態列裡的進度：[message]、百分比、進度條與「已下載／總大小」。
///
/// 還不知道總大小前（剛開始、或確認視窗還開著）顯示不確定進度條。
class UpdateDownloadProgressBar extends ConsumerWidget {
  /// 建立 [UpdateDownloadProgressBar]。
  const UpdateDownloadProgressBar({super.key, required this.message});

  /// 進度上方的說明文字（例如「正在下載新版本 v1.11.0...」）。
  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final p = ref.watch(updateDownloadProgressProvider);
    final fraction = p == null || p.total <= 0
        ? null
        : (p.bytes / p.total).clamp(0.0, 1.0);
    final accent =
        theme.snackBarTheme.actionTextColor ?? theme.colorScheme.inversePrimary;
    // 百分比與大小每次進度都會變；不排除的話外層的 live region 會一直重念，進度改由進度條的語意值提供。
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(message)),
            if (fraction != null)
              ExcludeSemantics(child: Text('${(fraction * 100).floor()}%')),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        // 預設底色在反色的狀態列上和進度色太接近（實機上金色對深咖啡），改用同色淡化。
        LinearProgressIndicator(
          value: fraction,
          color: accent,
          backgroundColor: accent.withValues(alpha: 0.25),
        ),
        if (fraction != null) ...[
          const SizedBox(height: AppSpacing.xs),
          ExcludeSemantics(
            child: Text(
              '${_mb(p!.bytes)} / ${_mb(p.total)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: DefaultTextStyle.of(context).style.color,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// 位元組換成「12.3 MB」。
  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
