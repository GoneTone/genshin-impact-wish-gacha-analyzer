import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/sister_apps.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/layout.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/page_header.dart';

/// 「所有遊戲版本」頁：本 App 在最上方，其他版本列出安裝狀態，已安裝的可直接開啟。
class GameVersionsPage extends ConsumerStatefulWidget {
  /// 建立 [GameVersionsPage]。
  const GameVersionsPage({super.key});

  @override
  ConsumerState<GameVersionsPage> createState() => _GameVersionsPageState();
}

/// [GameVersionsPage] 的狀態：App 回到前景時重新偵測安裝狀態。
class _GameVersionsPageState extends ConsumerState<GameVersionsPage> {
  /// 監聽 App 回到前景。
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        for (final v in otherGameVersions) {
          ref.invalidate(gameInstallStatusProvider(v));
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final sectionStyle = theme.textTheme.titleSmall?.copyWith(
      color: tokens.textSecondary,
      fontWeight: FontWeight.w600,
    );
    return SingleChildScrollView(
      padding: EdgeInsets.all(pagePaddingOf(context)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: l.gameVersionsTitle,
                subtitle: l.gameVersionsSubtitle,
                icon: Icons.swap_horiz,
              ),
              Text(l.gameVersionsCurrent, style: sectionStyle),
              const SizedBox(height: AppSpacing.s),
              _GameVersionCard(version: currentGameVersion, isCurrent: true),
              const SizedBox(height: AppSpacing.xl),
              Wrap(
                spacing: AppSpacing.m,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(l.gameVersionsOthers, style: sectionStyle),
                  Text(
                    l.gameVersionsDeviceNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s),
              for (final v in otherGameVersions) ...[
                _GameVersionCard(version: v, isCurrent: false),
                const SizedBox(height: AppSpacing.m),
              ],
              const SizedBox(height: AppSpacing.s),
              Text(
                l.gameVersionsFuture,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一個遊戲版本的卡片：圖示、名稱、狀態標籤、三個連結，已安裝的其他版本多一顆開啟。
class _GameVersionCard extends ConsumerWidget {
  /// 建立 [_GameVersionCard]。
  const _GameVersionCard({required this.version, required this.isCurrent});

  /// 卡片代表的遊戲版本。
  final GameVersion version;

  /// 是否為本 App（金框、使用中標籤、沒有開啟按鈕）。
  final bool isCurrent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final status = isCurrent
        ? null
        : ref.watch(gameInstallStatusProvider(version)).value;
    final canOpen = status?.installed == true;
    final bottomOpen = phoneOrientationOf(context) == PhoneOrientation.portrait;
    final id = version.id.name;

    final Widget? chip = isCurrent
        ? _StatusChip(
            icon: Icons.circle,
            iconSize: 8,
            label: l.gameVersionsInUse,
            color: tokens.accentPrimary,
            trailing: 'v${ref.watch(appVersionProvider)}',
          )
        : switch (status) {
            InstallStatus(installed: true, :final version) => _StatusChip(
              icon: Icons.check,
              label: l.gameVersionsInstalled,
              color: tokens.stateSuccess,
              trailing: version == null ? null : 'v$version',
            ),
            InstallStatus() => _StatusChip(
              icon: Icons.remove,
              label: l.gameVersionsNotInstalled,
              color: tokens.textMuted,
            ),
            null => null,
          };

    Widget openButton() => FilledButton.icon(
      key: ValueKey('gameVersions.open.$id'),
      onPressed: () => _open(context, ref),
      icon: const Icon(Icons.play_arrow),
      label: Text(l.gameVersionsOpen),
    );

    return Container(
      key: ValueKey('gameVersions.card.$id'),
      padding: const EdgeInsets.all(AppSpacing.l),
      decoration: BoxDecoration(
        color: isCurrent ? tokens.surfaceCardHigh : tokens.surfaceCard,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: isCurrent ? tokens.accentPrimary : tokens.borderSubtle,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Image.asset(
                version.iconAsset,
                width: 48,
                height: 48,
                filterQuality: FilterQuality.high,
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(version.name(l), style: theme.textTheme.titleMedium),
                    if (chip != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      chip,
                    ],
                  ],
                ),
              ),
              if (canOpen && !bottomOpen) ...[
                const SizedBox(width: AppSpacing.m),
                openButton(),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.m),
          Wrap(
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.s,
            children: [
              _LinkButton(
                key: ValueKey('gameVersions.link.$id.github'),
                icon: FontAwesomeIcons.github,
                label: 'GitHub',
                uri: version.githubUri,
              ),
              _LinkButton(
                key: ValueKey('gameVersions.link.$id.windows'),
                icon: FontAwesomeIcons.windows,
                label: 'Windows',
                uri: version.windowsDownloadUri,
              ),
              _LinkButton(
                key: ValueKey('gameVersions.link.$id.play'),
                icon: FontAwesomeIcons.googlePlay,
                label: 'Google Play',
                uri: version.playUri,
              ),
            ],
          ),
          if (canOpen && bottomOpen) ...[
            const SizedBox(height: AppSpacing.m),
            SizedBox(height: 48, child: openButton()),
          ],
        ],
      ),
    );
  }

  /// 開啟 [version]；失敗時提示並重新偵測安裝狀態。
  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final ok = await ref.read(sisterAppsProvider).open(version);
    if (ok || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.gameVersionsOpenFailed),
      ),
    );
    ref.invalidate(gameInstallStatusProvider(version));
  }
}

/// 名稱下方的狀態標籤：符號＋文字（顏色之外也靠文字區分），可附加尾端文字。
class _StatusChip extends StatelessWidget {
  /// 建立 [_StatusChip]。
  const _StatusChip({
    required this.icon,
    required this.label,
    required this.color,
    this.iconSize = 14,
    this.trailing,
  });

  /// 前置符號。
  final IconData icon;

  /// 前置符號大小（圓點要比勾勾、橫線小才看起來一致）。
  final double iconSize;

  /// 狀態文字。
  final String label;

  /// 標籤顏色。
  final Color color;

  /// 標籤後方的附加文字（例如版本號）。
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    return Wrap(
      spacing: AppSpacing.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: iconSize, color: color),
            const SizedBox(width: AppSpacing.xs),
            Text(label, style: style?.copyWith(color: color)),
          ],
        ),
        if (trailing != null)
          Text(trailing!, style: style?.copyWith(color: theme.gacha.textMuted)),
      ],
    );
  }
}

/// 外部連結按鈕：品牌圖示＋文字＋↗，以外部瀏覽器開啟。
class _LinkButton extends StatelessWidget {
  /// 建立 [_LinkButton]。
  const _LinkButton({
    super.key,
    required this.icon,
    required this.label,
    required this.uri,
  });

  /// 品牌圖示。
  final FaIconData icon;

  /// 按鈕文字。
  final String label;

  /// 點擊開啟的網址。
  final Uri uri;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () => openExternalUrl(uri),
    icon: FaIcon(icon, size: 16),
    label: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(label)),
        const SizedBox(width: AppSpacing.xs),
        const Icon(Icons.north_east, size: 14),
      ],
    ),
  );
}
