import 'package:material_ui/material_ui.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/team_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';

/// 團隊資訊列：4 個社群 icon（Facebook / Discord / Line / GitHub）+ 分隔線 + 團隊名稱連結。
///
/// 電腦版放在底部狀態列右側；手機排版放在抽屜底部（[stacked]）。
class TeamLinksBar extends StatelessWidget {
  /// 建立 [TeamLinksBar]；[compact] 為手機排版的圖示列，[stacked] 為上下兩行。
  const TeamLinksBar({super.key, this.compact = false, this.stacked = false});

  /// 手機排版：只留四個圖示，觸控區放大到 48dp。
  final bool compact;

  /// 上下兩行：第一行 4 個 48dp 圖示，第二行團隊名稱（放不下時換行）；各自置中、不畫分隔線。
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    final bigTargets = compact || stacked;
    final icons = [
      for (final (icon, tooltip, url) in [
        (FontAwesomeIcons.facebookF, 'Facebook', TeamInfo.facebookUrl),
        (FontAwesomeIcons.discord, 'Discord', TeamInfo.discordUrl),
        (FontAwesomeIcons.line, 'Line', TeamInfo.lineUrl),
        (FontAwesomeIcons.github, 'GitHub', AppRepo.githubUrl),
      ])
        _IconLink(icon: icon, tooltip: tooltip, url: url, compact: bigTargets),
    ];
    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: icons),
          AppLink(
            url: TeamInfo.websiteUrl,
            child: Text(
              TeamInfo.name,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...icons,
        if (!compact) ...[
          const SizedBox(width: AppSpacing.xs),
          Container(width: 1, height: 16, color: tokens.textMuted),
          const SizedBox(width: AppSpacing.s),
          AppLink(
            url: TeamInfo.websiteUrl,
            child: Text(
              TeamInfo.name,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ],
    );
  }
}

/// 單一社群平台的圖示連結按鈕。
class _IconLink extends StatelessWidget {
  /// 建立 [_IconLink]。
  const _IconLink({
    required this.icon,
    required this.tooltip,
    required this.url,
    required this.compact,
  });

  /// FontAwesome 圖示。
  final FaIconData icon;

  /// Tooltip 文字。
  final String tooltip;

  /// 點擊後開啟的目標 URL。
  final String url;

  /// 手機排版：觸控區 48dp。
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    return IconButton(
      tooltip: tooltip,
      iconSize: 16,
      // compact 密度會把 48dp 觸控區縮成 40，手機排版改回標準密度。
      visualDensity: compact ? VisualDensity.standard : VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
      constraints: compact
          ? const BoxConstraints(minWidth: 48, minHeight: 48)
          : const BoxConstraints(minWidth: 40, minHeight: 32),
      mouseCursor: SystemMouseCursors.click,
      icon: FaIcon(icon, color: tokens.textSecondary),
      onPressed: () {
        final uri = Uri.tryParse(url);
        if (uri == null) {
          Logger('ui.link').warning('TeamLinksBar: invalid url "$url"');
          return;
        }
        openExternalUrl(uri);
      },
    );
  }
}
