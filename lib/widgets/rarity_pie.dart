import 'package:material_ui/material_ui.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_stats.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/cards/chart_card.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/distribution_legend.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/distribution_ring_pie.dart';

/// 將 [stats] 轉為稀有度 [DistributionEntry] 列表，供圖例或 Pie chart 使用。
List<DistributionEntry> rarityDistributionEntries(
  GachaStats stats,
  GachaTokens tokens,
  AppLocalizations l,
) {
  return [
    DistributionEntry(
      color: tokens.fiveStar,
      name: l.rarityStar(5),
      count: stats.fiveStarCount,
      rate: stats.fiveStarRate,
    ),
    DistributionEntry(
      color: tokens.fourStar,
      name: l.rarityStar(4),
      count: stats.fourStarCount,
      rate: stats.fourStarRate,
    ),
    DistributionEntry(
      color: tokens.threeStar,
      name: l.rarityStar(3),
      count: stats.threeStarCount,
      rate: stats.threeStarRate,
    ),
    if (stats.twoStarCount > 0)
      DistributionEntry(
        color: tokens.twoStar,
        name: l.rarityStar(2),
        count: stats.twoStarCount,
        rate: stats.twoStarRate,
      ),
  ];
}

/// 以圓環 Pie chart 呈現稀有度分佈的 widget。
class RarityPie extends StatelessWidget {
  /// 建立 [RarityPie]。
  const RarityPie({
    super.key,
    required this.stats,
    this.animationDuration = const Duration(milliseconds: 600),
    this.diameter = kDefaultRingDiameter,
  });

  /// 圓環直徑。
  final double diameter;

  /// 用於計算各 Pie 區塊比例的統計資料。
  final GachaStats stats;

  /// Pie chart 動畫時長。
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;

    return DistributionRingPie(
      entries: rarityDistributionEntries(stats, tokens, l),
      total: stats.total,
      animationDuration: animationDuration,
      diameter: diameter,
    );
  }
}

/// 稀有度分佈 ChartCard（標題 + [RarityPie] + 圖例），overview / banner 兩頁共用。
class RarityChartCard extends StatelessWidget {
  /// 建立 [RarityChartCard]。
  const RarityChartCard({
    super.key,
    required this.stats,
    this.layout = ChartCardLayout.standard,
  });

  /// 稀有度統計資料。
  final GachaStats stats;

  /// 卡片版面。
  final ChartCardLayout layout;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    return ChartCard(
      layout: layout,
      title: l.statsRarityDistribution,
      icon: Icons.pie_chart_outline,
      chart: RarityPie(stats: stats, diameter: layout.chartDiameter),
      legend: DistributionLegend(
        compact: layout.isCompact,
        entries: rarityDistributionEntries(stats, tokens, l),
      ),
    );
  }
}
