import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/gacha_filter.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/item_type_kind.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/record_filter.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';

/// 祈願記錄的搜尋與篩選列，包含文字搜尋、稀有度與物品類型 dropdown。
class SearchFilterBar extends StatefulWidget {
  /// 建立 [SearchFilterBar]。
  const SearchFilterBar({
    super.key,
    required this.state,
    required this.availableItemTypes,
    required this.onFilterChanged,
    required this.onClear,
    this.trailing,
  });

  /// 當前篩選狀態。
  final RecordFilterState state;

  /// 當前 banner 出現過的類型聚合鍵集合（已排序、去重），用來建構動態 dropdown。
  final List<String> availableItemTypes;

  /// 篩選條件變更時的回呼。
  final ValueChanged<RecordFilter> onFilterChanged;

  /// 清除所有篩選條件的回呼。
  final VoidCallback onClear;

  /// 接在篩選控制項（含「清除篩選」）之後、同一個 [Wrap] 的尾端元件，例如排序按鈕。
  final Widget? trailing;

  @override
  State<SearchFilterBar> createState() => _SearchFilterBarState();
}

/// [SearchFilterBar] 的 State：管理輸入控制器與 debounce 計時器。
class _SearchFilterBarState extends State<SearchFilterBar>
    with AutomaticKeepAliveClientMixin {
  /// 放在按需建構的清單裡時，捲出畫面也保留本地狀態。
  @override
  bool get wantKeepAlive => true;

  /// 搜尋欄位的文字控制器。
  late final TextEditingController _ctrl;

  /// 文字輸入的 debounce 計時器，避免每次按鍵都觸發篩選。
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.state.filter.query);
  }

  @override
  void didUpdateWidget(covariant SearchFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.filter.query != _ctrl.text) {
      _ctrl.text = widget.state.filter.query;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  /// 使用者輸入搜尋文字時，debounce 200ms 後再觸發篩選。
  void _onQueryChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      widget.onFilterChanged(widget.state.filter.copyWith(query: text));
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: AppSpacing.s,
        runSpacing: AppSpacing.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            // 窄寬度（手機）搜尋欄獨佔一行，其餘篩選換到下一行。
            width: constraints.maxWidth < _narrowWidth
                ? constraints.maxWidth
                : 240,
            child: TextField(
              controller: _ctrl,
              decoration: InputDecoration(
                hintText: l.filterSearchHint,
                prefixIcon: const Icon(Icons.search, size: 18),
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.m,
                  vertical: AppSpacing.s,
                ),
                isDense: true,
              ),
              onChanged: _onQueryChanged,
            ),
          ),
          _dropdown<RarityFilter>(
            maxWidth: constraints.maxWidth,
            value: widget.state.filter.rarity,
            onChanged: (v) {
              if (v != null) {
                widget.onFilterChanged(widget.state.filter.copyWith(rarity: v));
              }
            },
            options: [
              (RarityFilter.all, l.filterRarityAll),
              (RarityFilter.fiveStar, l.filterRarityRankOnly(l.rarityStar(5))),
              (RarityFilter.fourStar, l.filterRarityRankOnly(l.rarityStar(4))),
            ],
          ),
          _dropdown<String?>(
            maxWidth: constraints.maxWidth,
            value: widget.state.filter.itemType,
            onChanged: (v) {
              widget.onFilterChanged(widget.state.filter.copyWith(itemType: v));
            },
            options: [
              (null, l.filterKindAll),
              for (final t in widget.availableItemTypes)
                (t, itemTypeKeyLabel(t, l)),
            ],
          ),
          if (widget.state.filter.hasAny)
            TextButton.icon(
              onPressed: widget.onClear,
              icon: const Icon(Icons.clear, size: 16),
              label: Text(l.filterClear),
            ),
          ?widget.trailing,
        ],
      ),
    );
  }

  /// 篩選下拉選單，[options] 為（值, 顯示文字）。
  ///
  /// 寬度依選項決定但不超過 [maxWidth]（整列寬）：長語系在大字級時選項會比手機整列還寬，
  /// 這時按鈕上的已選項目以「…」截斷，展開的清單仍顯示完整文字。
  Widget _dropdown<T>({
    required double maxWidth,
    required T value,
    required ValueChanged<T?> onChanged,
    required List<(T, String)> options,
  }) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: maxWidth),
    child: IntrinsicWidth(
      child: DropdownButton<T>(
        isExpanded: true,
        value: value,
        onChanged: onChanged,
        // 包 DropdownMenuItem 才會和原本一樣垂直置中；直接放 Text 會被撐成整個按鈕高、字貼在頂端。
        selectedItemBuilder: (context) => [
          for (final (v, label) in options)
            DropdownMenuItem<T>(
              value: v,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
        ],
        items: [
          for (final (v, label) in options)
            DropdownMenuItem<T>(value: v, child: Text(label)),
        ],
      ),
    ),
  );

  /// 小於此可用寬度時搜尋欄佔滿整行（和記錄卡片列同一個門檻）。
  static const double _narrowWidth = 600;
}
