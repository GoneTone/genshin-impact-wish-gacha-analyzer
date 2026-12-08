import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/layout.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/dialog_toast.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/item_image_actions.dart';

/// 會觸發長按選單的指標種類（觸控與觸控筆）；滑鼠長按不算，維持桌面的單擊行為。
const Set<PointerDeviceKind> kTouchLikeDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
};

/// 開啟全螢幕 lightbox 顯示 [imageFile]：滑鼠可滾輪／單擊縮放，觸控可雙指縮放／點兩下縮放／往下滑關閉；
/// 都可拖曳平移、右鍵或長按叫出選單、ESC／點背景／X 關閉。
/// [suggestedBaseName] 為 copy／save 對話框的建議檔名（不含副檔名）。
///
/// [maxDecodeWidth]／[maxDecodeHeight] 非 null 時以 [ResizeImage] 等比縮小解碼，避免超大圖吃光記憶體。
///
/// [showImageActions] 為 false 時不提供物品圖選單（右上 `⋮` 鈕、右鍵、長按），只保留縮放與關閉。
Future<void> showZoomableImageOverlay(
  BuildContext context, {
  required File imageFile,
  required String suggestedBaseName,
  int? maxDecodeWidth,
  int? maxDecodeHeight,
  bool showImageActions = true,
}) {
  Logger('gacha.hoyowiki.zoom').info('overlay open file=${imageFile.path}');
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.75),
    // barrierDismissible: true 讓 Flutter Navigator 內建 ESC 關閉生效。
    barrierDismissible: true,
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.zero,
      child: ZoomableImageOverlay(
        imageFile: imageFile,
        suggestedBaseName: suggestedBaseName,
        maxDecodeWidth: maxDecodeWidth,
        maxDecodeHeight: maxDecodeHeight,
        showImageActions: showImageActions,
      ),
    ),
  );
}

/// 全螢幕 lightbox 圖片檢視器；獨立可重用，不耦合 caller。
class ZoomableImageOverlay extends ConsumerStatefulWidget {
  /// 建立 [ZoomableImageOverlay]。
  const ZoomableImageOverlay({
    super.key,
    required this.imageFile,
    required this.suggestedBaseName,
    this.maxDecodeWidth,
    this.maxDecodeHeight,
    this.showImageActions = true,
  });

  /// 要顯示的本地圖檔。
  final File imageFile;

  /// copy／save「另存」對話框的建議檔名（不含副檔名）。
  final String suggestedBaseName;

  /// 解碼寬度上限（像素）；null 表示不限。
  final int? maxDecodeWidth;

  /// 解碼高度上限（像素）；null 表示不限。
  final int? maxDecodeHeight;

  /// 是否提供物品圖選單（複製／儲存／分享）；false 時隱藏 `⋮` 鈕並停用右鍵與長按選單。
  final bool showImageActions;

  @override
  ConsumerState<ZoomableImageOverlay> createState() =>
      _ZoomableImageOverlayState();
}

/// [ZoomableImageOverlay] 的 state — 管理 [_ctrl] 縮放矩陣與 close 路徑。
class _ZoomableImageOverlayState extends ConsumerState<ZoomableImageOverlay> {
  /// 縮放最小值（= fit，整圖可見）。
  static const double _minScale = 1.0;

  /// 縮放最大值。
  static const double _maxScale = 5.0;

  /// 滑鼠滾輪每一格的縮放係數（×1.1 in / ÷1.1 out）。
  static const double _wheelStep = 1.1;

  /// 放大狀態的目標 scale；fit ↔ 此值切換。
  static const double _zoomedScale = 2.0;

  /// 觸控往下拖超過這個距離（且以垂直為主）就關閉。
  static const double _swipeCloseDistance = 120;

  /// 量觸控連點間隔用的時鐘（不加 DoubleTapGestureRecognizer，避免拖慢滑鼠單擊）。
  final Stopwatch _tapClock = Stopwatch()..start();

  /// 上一次觸控點擊的時間與位置；用來判斷「點兩下」。
  ({Duration time, Offset position})? _lastTouchTap;

  /// 觸控往下滑關閉：按下時的位置；多指、滑鼠或已放大時為 null。
  Offset? _swipeStart;

  /// 目前按著的指標數（雙指縮放時不判斷往下滑）。
  int _pointers = 0;

  /// 控制 InteractiveViewer 的 Matrix4；wheel / 單擊會手動設置 scale，
  /// InteractiveViewer 自動處理 pan。
  final TransformationController _ctrl = TransformationController();

  /// 共用的圖片 provider；同時餵給 [Image] 渲染與 [_stream] 取得 intrinsic size，
  /// 避免兩次 decode。有解碼上限時包 [ResizeImage]，intrinsic size 即縮小後尺寸。
  late final ImageProvider<Object> _imageProvider =
      widget.maxDecodeWidth == null && widget.maxDecodeHeight == null
      ? FileImage(widget.imageFile)
      : ResizeImage(
          FileImage(widget.imageFile),
          width: widget.maxDecodeWidth,
          height: widget.maxDecodeHeight,
          policy: ResizeImagePolicy.fit,
        );

  /// [_imageProvider] resolve 出的 stream；用來監聽 decode 完成事件以取得 intrinsic size。
  ImageStream? _stream;

  /// 監聽 image decode 完成的 listener；[dispose] 內 removeListener 解除註冊。
  late final ImageStreamListener _streamListener = ImageStreamListener((
    info,
    _,
  ) {
    if (!mounted) return;
    setState(() {
      _imageSize = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
    });
  });

  /// image 的 intrinsic 大小；null 時為 decode 尚未完成。用來把圖片像素區精準框在
  /// BoxFit.contain 後的 painted rect 上：單擊該區縮放，落在 image 外的暗區則傳到
  /// 外層 GestureDetector 觸發關閉。
  Size? _imageSize;

  /// 目前是否已放大（scale > fit）；驅動圖片游標與縮放鈕 icon。
  bool _zoomed = false;

  /// 最近一次 layout 的 viewport 尺寸；供縮放鈕以 viewport 中心為焦點縮放，改變（轉向）時重設縮放。
  Size? _viewportSize;

  @override
  void initState() {
    super.initState();
    _stream = _imageProvider.resolve(ImageConfiguration.empty);
    _stream!.addListener(_streamListener);
    // 雙指縮放與轉向重設由 InteractiveViewer／post-frame 直接寫矩陣，一律從矩陣同步 _zoomed。
    _ctrl.addListener(_syncZoomed);
  }

  @override
  void dispose() {
    _stream?.removeListener(_streamListener);
    _ctrl.dispose();
    super.dispose();
  }

  /// 關 overlay 並 log 來源。[reason] 走 `backdrop | outside-image | button | swipe-down`；ESC 由 Navigator barrierDismissible 處理，不經此路徑。
  void _close(String reason) {
    Logger('gacha.hoyowiki.zoom').info('overlay close reason=$reason');
    Navigator.of(context).pop();
  }

  /// 以 [localFocal]（Listener / InteractiveViewer 局部座標）為中心套用 [scaleDelta]
  /// 倍縮放。公式：T(focal) · S(delta) · T(-focal) · M，確保焦點 scene 位置在縮放後不動。
  /// 新 scale 會 clamp 在 [_minScale]..[_maxScale]。
  void _zoomAt({required Offset localFocal, required double scaleDelta}) {
    final current = _ctrl.value.getMaxScaleOnAxis();
    final next = (current * scaleDelta).clamp(_minScale, _maxScale);
    // 回到 fit（_minScale）→ 強制單位矩陣，否則 focal-centered 縮放公式會留下
    // translation 殘量，讓 scale=1 時圖片仍偏離 viewport（要拖一下 InteractiveViewer
    // 的 pan handler 才會 clamp 回來）。InteractiveViewer 的 constrained=true 只
    // 在使用者互動 pan 時 clamp，手動寫 matrix 必須自己處理。
    if ((next - _minScale).abs() < 1e-6) {
      _ctrl.value = Matrix4.identity();
      return;
    }
    final actual = next / current;
    if ((actual - 1).abs() < 1e-6) return;
    _ctrl.value =
        (Matrix4.identity()
          ..translateByDouble(localFocal.dx, localFocal.dy, 0, 1)
          ..scaleByDouble(actual, actual, actual, 1)
          ..translateByDouble(-localFocal.dx, -localFocal.dy, 0, 1)) *
        _ctrl.value;
  }

  /// 處理 mouse wheel：向上（scrollDelta.dy < 0）放大、向下縮小，以游標為中心。
  /// 純水平滾動（dy == 0）忽略，避免 trackpad 兩指水平滑動誤觸發縮放。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (event.scrollDelta.dy == 0) return;
    final delta = event.scrollDelta.dy < 0 ? _wheelStep : 1 / _wheelStep;
    _zoomAt(localFocal: event.localPosition, scaleDelta: delta);
  }

  /// 由當前矩陣推導 [_zoomed]；有變才 setState（讓游標／icon 同步、避免多餘 rebuild）。
  void _syncZoomed() {
    final z = (_ctrl.value.getMaxScaleOnAxis() - _minScale).abs() >= 0.05;
    if (z != _zoomed) setState(() => _zoomed = z);
  }

  /// 點擊圖片或按縮放鈕：在 fit ↔ [_zoomedScale] 間切換，以 [viewportFocal]
  /// （viewport 局部座標）為焦點。
  void _toggleZoom(Offset viewportFocal) {
    final current = _ctrl.value.getMaxScaleOnAxis();
    final atFit = (current - _minScale).abs() < 0.05;
    final target = atFit ? _zoomedScale : _minScale;
    _zoomAt(localFocal: viewportFocal, scaleDelta: target / current);
    Logger(
      'gacha.hoyowiki.zoom',
    ).info('zoom toggle -> ${atFit ? 'in' : 'fit'}');
  }

  /// 點擊圖片：滑鼠單擊立即縮放；觸控單擊不做事，連點兩下才縮放。
  /// 無 DoubleTapGR，滑鼠單擊不受 kDoubleTapTimeout 影響。[viewportFocal] 為落點的 viewport 局部座標。
  void _onTapZoom(TapUpDetails details, Offset viewportFocal) {
    if (details.kind != PointerDeviceKind.touch) {
      _toggleZoom(viewportFocal);
      return;
    }
    final now = _tapClock.elapsed;
    final last = _lastTouchTap;
    if (last != null &&
        now - last.time <= kDoubleTapTimeout &&
        (details.localPosition - last.position).distance <= kDoubleTapSlop) {
      _lastTouchTap = null;
      _toggleZoom(viewportFocal);
      return;
    }
    _lastTouchTap = (time: now, position: details.localPosition);
  }

  /// 觸控按下：單指且未放大時記下起點，準備判斷往下滑關閉。
  void _onPointerDown(PointerDownEvent event) {
    _pointers++;
    _swipeStart =
        _pointers == 1 && event.kind == PointerDeviceKind.touch && !_zoomed
        ? event.position
        : null;
  }

  /// 觸控放開：往下拖得夠遠且以垂直為主就關閉（放大時拖曳是平移，不會走到這裡）。
  void _onPointerUp(PointerUpEvent event) {
    _pointers = (_pointers - 1).clamp(0, 99);
    final start = _swipeStart;
    _swipeStart = null;
    if (start == null) return;
    final delta = event.position - start;
    if (delta.dy > _swipeCloseDistance && delta.dy.abs() > 2 * delta.dx.abs()) {
      _close('swipe-down');
    }
  }

  /// 指標被取消（例如手勢被系統攔走）時重設狀態。
  void _onPointerCancel(PointerCancelEvent event) {
    _pointers = (_pointers - 1).clamp(0, 99);
    _swipeStart = null;
  }

  /// 記錄 viewport 大小；改變（轉向、視窗縮放）時把縮放重設回 fit，圖片不會卡在畫面外。
  void _resetOnViewportChange(Size viewport) {
    final last = _viewportSize;
    _viewportSize = viewport;
    if (last == null || last == viewport) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ctrl.value = Matrix4.identity();
    });
  }

  /// 共用的物品圖選單項目（複製／儲存／Android 分享）；⋮ 按鈕與右鍵選單共用。
  List<PopupMenuEntry<String>> _menuItems(AppLocalizations l) =>
      itemImageMenuItems(l, share: ref.read(isAndroidProvider));

  /// 分派選單選擇：記一行選單 log 後交給共用的物品圖動作。
  void _onMenuSelected(String value) {
    Logger('gacha.hoyowiki.zoom').info('menu $value');
    unawaited(
      runItemImageAction(
        value,
        file: widget.imageFile,
        suggestedBaseName: widget.suggestedBaseName,
        l: AppLocalizations.of(context)!,
        toast: (message) {
          if (mounted) showDialogToast(context, message);
        },
      ),
    );
  }

  /// 半透明黑底圓鈕包裝；右上角三顆按鈕共用，沿用既有 lightbox 視覺。
  Widget _circleButton(Widget child) => Material(
    color: Colors.black.withValues(alpha: 0.4),
    shape: const CircleBorder(),
    child: child,
  );

  /// 右鍵或長按在圖片上叫出與 ⋮ 相同的選單，位置跟著游標／手指；[source] 寫進 log。
  Future<void> _showContextMenu(
    Offset globalPosition, {
    String source = 'rightclick',
  }) async {
    final l = AppLocalizations.of(context)!;
    Logger('gacha.hoyowiki.zoom').info('menu open source=$source');
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: _menuItems(l),
    );
    if (selected == null || !mounted) return;
    _onMenuSelected(selected);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Stack(
      children: [
        // backdrop — 滿屏，點任一處（落在 InteractiveViewer 以外）即關閉。
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _close('backdrop'),
          ),
        ),
        // 中央圖片區 — 四周留給 backdrop tap 區（手機排版只留 8，讓圖片盡量大）。
        Padding(
          padding: EdgeInsets.all(isCompactLayout(context) ? 8 : 48),
          child: Listener(
            onPointerSignal: _onPointerSignal,
            onPointerDown: _onPointerDown,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: GestureDetector(
              // image 像素外的暗區（BoxFit.contain 留白）也視為背景，點擊立即關閉。
              // 只掛 onTap（不掛 onDoubleTap），TapGR 不會被 DoubleTapGR
              // arbitration 卡住 kDoubleTapTimeout（300ms）才 fire；單擊縮放
              // 下放到 image 上的內層 GestureDetector 處理。
              onTap: () => _close('outside-image'),
              child: InteractiveViewer(
                transformationController: _ctrl,
                panEnabled: true,
                // 雙指縮放交給 InteractiveViewer；滾輪／點擊縮放自己寫矩陣。
                scaleEnabled: true,
                // InteractiveViewer 開了縮放也會吃滾輪；係數設成無限大讓它每格縮放 1 倍，
                // 滾輪只走上面 Listener 的 1.1 倍，避免兩邊疊加。
                scaleFactor: double.infinity,
                minScale: _minScale,
                maxScale: _maxScale,
                child: Center(
                  // 把 image 包進 SizedBox 並 size 到 BoxFit.contain 後的 painted
                  // rect，讓內層 GestureDetector 只覆蓋圖片像素區；image 外的
                  // letterbox 暗區留給外層 GestureDetector 處理 onTap 關閉。
                  // _imageSize 為 null（decode 尚未完成）時退化為填滿可用空間，
                  // 此時 GD 暫時覆蓋整個 viewer；本地檔案 decode 通常在第一幀
                  // 就完成，使用者察覺不到。
                  child: LayoutBuilder(
                    builder: (_, constraints) {
                      _resetOnViewportChange(constraints.biggest);
                      final imgSize = _imageSize;
                      double w = constraints.maxWidth;
                      double h = constraints.maxHeight;
                      if (imgSize != null &&
                          imgSize.width > 0 &&
                          imgSize.height > 0) {
                        final scale = (w / imgSize.width) < (h / imgSize.height)
                            ? w / imgSize.width
                            : h / imgSize.height;
                        w = imgSize.width * scale;
                        h = imgSize.height * scale;
                      }
                      // SizedBox 相對 viewport 置中的偏移；tap 落點（SizedBox 局部）加此偏移
                      // 還原成 viewport 局部座標，與滾輪／縮放鈕同一座標空間。
                      final dx = (constraints.maxWidth - w) / 2;
                      final dy = (constraints.maxHeight - h) / 2;
                      return SizedBox(
                        width: w,
                        height: h,
                        child: MouseRegion(
                          cursor: _zoomed
                              ? SystemMouseCursors.zoomOut
                              : SystemMouseCursors.zoomIn,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            // 點擊圖片像素區 → fit↔2x 切換（焦點＝點擊落點還原成 viewport 座標）。
                            // 圖片不再點擊關閉；暗區關閉由外層 GD 處理（對應常見圖片檢視器的習慣）。
                            onTapUp: (d) =>
                                _onTapZoom(d, d.localPosition + Offset(dx, dy)),
                            onSecondaryTapDown: widget.showImageActions
                                ? (d) => unawaited(
                                    _showContextMenu(d.globalPosition),
                                  )
                                : null,
                            // 長按選單只給觸控：滑鼠按久一點放開仍要是單擊縮放（桌面行為不變）。
                            child: GestureDetector(
                              supportedDevices: kTouchLikeDevices,
                              onLongPressStart: widget.showImageActions
                                  ? (d) => unawaited(
                                      _showContextMenu(
                                        d.globalPosition,
                                        source: 'longpress',
                                      ),
                                    )
                                  : null,
                              child: Image(
                                image: _imageProvider,
                                fit: BoxFit.contain,
                                errorBuilder: (_, e, st) {
                                  Logger('gacha.hoyowiki.zoom').warning(
                                    'image errorBuilder file=${widget.imageFile.path}',
                                    e,
                                    st,
                                  );
                                  return const SizedBox.shrink();
                                },
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        // 右上角按鈕列 [⋮][🔍][✕] — 永遠最上層。
        PositionedDirectional(
          top: 16,
          end: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showImageActions) ...[
                _circleButton(
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert, color: Colors.white),
                      tooltip: '',
                      onSelected: _onMenuSelected,
                      itemBuilder: (_) => _menuItems(l),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              _circleButton(
                IconButton(
                  tooltip: _zoomed ? l.actionZoomOut : l.actionZoomIn,
                  icon: Icon(
                    _zoomed ? Icons.zoom_out : Icons.zoom_in,
                    color: Colors.white,
                  ),
                  onPressed: () => _toggleZoom(
                    _viewportSize?.center(Offset.zero) ?? Offset.zero,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _circleButton(
                IconButton(
                  tooltip: l.actionCloseImagePreview,
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => _close('button'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
