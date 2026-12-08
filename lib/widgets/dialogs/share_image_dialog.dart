import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/share_image_options.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/layout.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/zoomable_image_overlay.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/share/share_image_preview.dart';

/// 分享圖流程的 logger（命名空間 share.image）。
final _log = Logger('share.image');

/// 依選項產生分享圖 PNG 的函式。
typedef ShareImageRenderer =
    Future<Uint8List> Function(ShareImageOptions options);

/// 使用者在設定視窗按下動作時的結果：目前預覽的 PNG、對應選項與動作。
typedef ShareImageSelection = ({
  Uint8List png,
  ShareImageOptions options,
  ShareImageAction action,
});

/// 測試用：放大檢視暫存檔的寫入目錄；null 時用系統暫存目錄。
@visibleForTesting
Directory? shareImagePreviewTempDirOverride;

/// 開啟分享圖設定視窗，以 [render] 即時產生預覽。回傳 null 表示使用者取消。
Future<ShareImageSelection?> showShareImageDialog(
  BuildContext context, {
  required Brightness initialBrightness,
  required ShareImageRenderer render,
  required String suggestedName,
}) {
  return showDialog<ShareImageSelection>(
    context: context,
    builder: (_) => _ShareImageDialog(
      initialBrightness: initialBrightness,
      render: render,
      suggestedName: suggestedName,
    ),
  );
}

/// 分享圖設定視窗的實作 widget。
class _ShareImageDialog extends ConsumerStatefulWidget {
  /// 建立設定視窗。
  const _ShareImageDialog({
    required this.initialBrightness,
    required this.render,
    required this.suggestedName,
  });

  /// 初始亮暗模式，通常取自目前 app 主題。
  final Brightness initialBrightness;

  /// 依選項產生 PNG。
  final ShareImageRenderer render;

  /// 分享圖的完整建議檔名（含 .png）；放大檢視另存時去掉副檔名使用。
  final String suggestedName;

  @override
  ConsumerState<_ShareImageDialog> createState() => _ShareImageDialogState();
}

/// State for [_ShareImageDialog]；管理選項、預覽暫存與渲染排程。
class _ShareImageDialogState extends ConsumerState<_ShareImageDialog> {
  /// 目前選擇的選項。
  late ShareImageOptions _options = ShareImageOptions(
    brightness: widget.initialBrightness,
  );

  /// 已產生過的選項組合與其 PNG。
  final _cache = <ShareImageOptions, Uint8List>{};

  /// 是否有渲染進行中（同一時間只跑一個）。
  bool _rendering = false;

  /// 產生失敗、等待使用者重試的選項。
  ShareImageOptions? _failed;

  /// 產生中佔位區塊的寬高比，沿用最近一張圖。
  double _aspectRatio = kShareCardDefaultAspectRatio;

  /// 本次開啟視窗的識別碼，用於放大檢視暫存檔名。
  final _sessionId = DateTime.now().microsecondsSinceEpoch;

  /// 本次開啟視窗寫出的放大檢視暫存檔，關閉時刪除。
  final _zoomFiles = <ShareImageOptions, File>{};

  /// 是否正在寫暫存檔或顯示放大檢視，避免連點重複開啟。
  bool _zooming = false;

  @override
  void initState() {
    super.initState();
    _ensureRendered();
  }

  @override
  void dispose() {
    for (final file in _zoomFiles.values) {
      file.delete().ignore();
    }
    super.dispose();
  }

  /// 目前選項沒有暫存、沒失敗且沒有渲染在跑時，開始產生目前選項；
  /// 結束後一律寫入暫存，若選項已改變再接著產生新的選項。
  void _ensureRendered() {
    if (_rendering || _cache.containsKey(_options) || _failed == _options) {
      return;
    }
    final target = _options;
    _rendering = true;
    widget
        .render(target)
        .then(
          (png) {
            _cache[target] = png;
            _aspectRatio = pngAspectRatio(png);
          },
          onError: (Object e, StackTrace st) {
            _log.warning(
              'preview render failed brightness=${target.brightness.name} '
              'showFullUid=${target.showFullUid}',
              e,
              st,
            );
            if (target == _options) _failed = target;
          },
        )
        .whenComplete(() {
          _rendering = false;
          // 已關閉、正在跑退場動畫時仍 mounted：不再重建成失敗狀態或排下一張。
          // 用 isActive 而非 isCurrent，放大檢視蓋在上面時仍要繼續產生。
          if (!mounted || !(ModalRoute.of(context)?.isActive ?? true)) return;
          setState(() {});
          _ensureRendered();
        });
  }

  /// 套用新選項並視需要產生預覽。
  void _setOptions(ShareImageOptions options) {
    if (_cache.containsKey(options)) {
      _log.info(
        'preview cache hit brightness=${options.brightness.name} '
        'showFullUid=${options.showFullUid}',
      );
    }
    setState(() {
      _options = options;
      _failed = null;
    });
    _ensureRendered();
  }

  /// 重新產生目前選項。
  void _retry() {
    setState(() => _failed = null);
    _ensureRendered();
  }

  /// 把目前預覽寫到暫存檔後開啟全螢幕放大檢視；寫檔失敗則略過。
  Future<void> _zoom() async {
    if (_zooming) return;
    final options = _options;
    final png = _cache[options];
    if (png == null) return;
    _zooming = true;
    try {
      var file = _zoomFiles[options];
      if (file == null) {
        final uid = options.showFullUid ? 'full' : 'masked';
        try {
          final dir =
              shareImagePreviewTempDirOverride ?? await getTemporaryDirectory();
          file = File(
            '${dir.path}${Platform.pathSeparator}share_preview_${_sessionId}_'
            '${options.brightness.name}_$uid.png',
          );
          // 寫入前先登記，寫到一半關閉視窗時 dispose 仍會嘗試刪除。
          _zoomFiles[options] = file;
          await file.writeAsBytes(png);
        } catch (e, st) {
          _zoomFiles.remove(options);
          _log.warning(
            'preview zoom temp file write failed '
            'brightness=${options.brightness.name} uid=$uid',
            e,
            st,
          );
          return;
        }
      }
      // 寫檔期間視窗已關閉或正在退場：不在關閉中的視窗上開放大檢視；dispose 可能早於
      // 登記或寫入完成，這裡補刪（重複刪除會被忽略）。
      if (!mounted || !(ModalRoute.of(context)?.isActive ?? true)) {
        file.delete().ignore();
        return;
      }
      final mq = MediaQuery.of(context);
      await showZoomableImageOverlay(
        context,
        imageFile: file,
        suggestedBaseName: widget.suggestedName.replaceFirst(
          RegExp(r'\.png$'),
          '',
        ),
        maxDecodeWidth: (mq.size.width * mq.devicePixelRatio * 2).round(),
        maxDecodeHeight: 8192,
        showImageActions: false,
      );
    } finally {
      _zooming = false;
    }
  }

  /// 以目前選項的預覽與 [action] 關閉視窗；目前選項尚無預覽時不動作。
  void _finish(ShareImageAction action) {
    final png = _cache[_options];
    if (png == null) return;
    _log.info(
      'share image action=${action.name} '
      'brightness=${_options.brightness.name} '
      'showFullUid=${_options.showFullUid}',
    );
    Navigator.of(context).pop((png: png, options: _options, action: action));
  }

  /// 帶儲存圖示的主要按鈕；空間不足時文字等比縮小以完整顯示。
  Widget _saveButton(AppLocalizations l, VoidCallback? onPressed) =>
      FilledButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.save_alt),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(l.shareImageActionSave, maxLines: 1),
        ),
      );

  /// 底部按鈕列：手機（直橫向）一律用圖示鈕加「儲存」並省略取消；其餘單行放得下
  /// 就用帶圖示的文字按鈕加取消，放不下改用手機的圖示列。
  ///
  /// 都只交給 OverflowBar 一個子項，按鈕不會被改成直排。
  List<Widget> _actions(
    AppLocalizations l, {
    required bool android,
    required bool ready,
  }) {
    VoidCallback? on(ShareImageAction action) =>
        ready ? () => _finish(action) : null;
    // 儲存鈕空間不夠時文字等比縮小。
    final iconRow = Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          onPressed: on(ShareImageAction.copy),
          icon: const Icon(Icons.copy),
          tooltip: l.shareImageActionCopy,
        ),
        if (android)
          IconButton(
            onPressed: on(ShareImageAction.share),
            icon: const Icon(Icons.share),
            tooltip: l.actionShare,
          ),
        const SizedBox(width: AppSpacing.s),
        Flexible(child: _saveButton(l, on(ShareImageAction.save))),
      ],
    );
    if (isCompactLayout(context)) return [iconRow];
    // 間距 8 與 AlertDialog 按鈕列（OverflowBar）的預設間距相同。
    final textRow = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.actionCancel),
        ),
        TextButton.icon(
          onPressed: on(ShareImageAction.copy),
          icon: const Icon(Icons.copy),
          label: Text(l.shareImageActionCopy),
        ),
        if (android)
          TextButton.icon(
            onPressed: on(ShareImageAction.share),
            icon: const Icon(Icons.share),
            label: Text(l.actionShare),
          ),
        _saveButton(l, on(ShareImageAction.save)),
      ],
    );
    return [_FitActions(wide: textRow, narrow: iconRow)];
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final android = ref.watch(isAndroidProvider);
    final png = _cache[_options];
    final stacked =
        isCompactLayout(context) &&
        phoneOrientationOf(context) != PhoneOrientation.landscape;

    final preview = ShareImagePreview(
      png: png,
      failed: _failed == _options,
      aspectRatio: _aspectRatio,
      onRetry: _retry,
      onZoom: _zoom,
    );
    final settings = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l.shareImageThemeLabel),
        const SizedBox(height: AppSpacing.s),
        SegmentedButton<Brightness>(
          segments: [
            ButtonSegment(
              value: Brightness.dark,
              label: Text(l.shareImageThemeDark),
            ),
            ButtonSegment(
              value: Brightness.light,
              label: Text(l.shareImageThemeLight),
            ),
          ],
          selected: {_options.brightness},
          onSelectionChanged: (s) => _setOptions(
            ShareImageOptions(
              brightness: s.first,
              showFullUid: _options.showFullUid,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _options.showFullUid,
          onChanged: (v) => _setOptions(
            ShareImageOptions(brightness: _options.brightness, showFullUid: v),
          ),
          title: Text(l.shareImageShowFullUid),
          subtitle: Text(l.shareImageShowFullUidHint),
        ),
      ],
    );

    return AppDialog(
      size: AppDialogSize.xl,
      title: Text(l.shareImageDialogTitle),
      // 撐滿 AppDialog 的最大高度，預覽框大小才不會隨狀態跳動。
      content: SizedBox(
        height: double.infinity,
        child: stacked
            ? LayoutBuilder(
                builder: (context, constraints) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: preview),
                    const SizedBox(height: AppSpacing.xl),
                    // 電腦版最小視窗也會堆疊：設定區最多佔一半高度，超出時自己捲動。
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: constraints.maxHeight / 2,
                      ),
                      child: SingleChildScrollView(child: settings),
                    ),
                  ],
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: preview),
                  const SizedBox(width: AppSpacing.xl),
                  SizedBox(
                    width: 280,
                    child: SingleChildScrollView(child: settings),
                  ),
                ],
              ),
      ),
      actions: _actions(l, android: android, ready: png != null),
    );
  }
}

/// 非手機的按鈕列：[wide] 單行放得下就顯示它，否則改顯示 [narrow]。
///
/// 第一個子項是只拿來量寬度的 [wide] 副本（不繪製、不可點、不可聚焦、不進語意樹）；
/// 實際顯示的那列由 [LayoutBuilder] 依量到的寬度擇一建構，沒選上的不在 widget tree 裡。
class _FitActions extends MultiChildRenderObjectWidget {
  /// 建立按鈕列。
  _FitActions({required Widget wide, required Widget narrow})
    : super(
        children: [
          ExcludeFocus(child: wide),
          LayoutBuilder(
            builder: (context, constraints) {
              final probe = context
                  .findAncestorRenderObjectOfType<_RenderFitActions>()!;
              return probe.wideWidth <= constraints.maxWidth ? wide : narrow;
            },
          ),
        ],
      );

  @override
  _RenderFitActions createRenderObject(BuildContext context) =>
      _RenderFitActions();

  @override
  MultiChildRenderObjectElement createElement() => _FitActionsElement(this);
}

/// [_FitActions] 的 element：測試 finder 只走實際顯示的那列，略過量寬度用的副本。
class _FitActionsElement extends MultiChildRenderObjectElement {
  /// 建立 element。
  _FitActionsElement(_FitActions super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) =>
      visitor(children.last);
}

/// [_RenderFitActions] 子項的 parent data（兩個子項都畫在原點，不需額外欄位）。
class _FitActionsParentData extends ContainerBoxParentData<RenderBox> {}

/// [_FitActions] 的 render box：先量第一個子項的單行寬度，再排、畫第二個子項。
class _RenderFitActions extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FitActionsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FitActionsParentData> {
  /// 文字按鈕列單行所需寬度；每次排版先量，再排第二個子項（其 builder 會讀它）。
  double wideWidth = 0;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FitActionsParentData) {
      child.parentData = _FitActionsParentData();
    }
  }

  @override
  void performLayout() {
    firstChild!.layout(
      BoxConstraints(maxHeight: constraints.maxHeight),
      parentUsesSize: true,
    );
    wideWidth = firstChild!.size.width;
    lastChild!.layout(constraints, parentUsesSize: true);
    size = lastChild!.size;
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(lastChild!, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      lastChild!.hitTest(result, position: position);

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(lastChild!);
}
