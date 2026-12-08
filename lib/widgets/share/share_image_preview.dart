import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../theme/tokens.dart';

/// 分享圖卡片尚無實際圖片時的佔位寬高比（寬／高），對應 1200×1600。
const double kShareCardDefaultAspectRatio = 1200 / 1600;

/// 讀 PNG IHDR 取得寬高比（寬／高）。
double pngAspectRatio(Uint8List png) {
  final data = ByteData.sublistView(png);
  return data.getUint32(16) / data.getUint32(20);
}

/// 寬高比 [aspectRatio]（寬／高）的內容以 contain 方式放進 [bounds] 後的尺寸，不裁切也不變形。
Size _containedSize(double aspectRatio, Size bounds) =>
    applyBoxFit(BoxFit.contain, Size(aspectRatio, 1), bounds).destination;

/// 圖片或骨架外框：背景層柔和陰影，前景層 1 px 邊線，不改變子元件尺寸。
class _PreviewFrame extends StatelessWidget {
  /// 建立外框。
  const _PreviewFrame({required this.child});

  /// 被框住的內容。
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      position: DecorationPosition.background,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: tokens.borderEmphasis),
        ),
        position: DecorationPosition.foreground,
        child: child,
      ),
    );
  }
}

/// 分享圖設定 dialog 的預覽框：依狀態顯示產生中骨架、已完成圖片或失敗重試。
///
/// `png == null && !failed` 為產生中；[failed] 為失敗；其餘為已完成。
class ShareImagePreview extends StatelessWidget {
  /// 建立預覽框。
  const ShareImagePreview({
    super.key,
    required this.png,
    required this.failed,
    required this.aspectRatio,
    required this.onRetry,
    required this.onZoom,
  });

  /// 已產生的 PNG；產生中或失敗時為 null。
  final Uint8List? png;

  /// 是否產生失敗。
  final bool failed;

  /// 產生中佔位區塊的寬高比（寬／高）。
  final double aspectRatio;

  /// 點擊失敗狀態的重試鈕。
  final VoidCallback onRetry;

  /// 點擊圖片或放大鈕。
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    final bytes = png;
    final Widget body;
    if (failed) {
      body = _FailedBody(onRetry: onRetry);
    } else if (bytes == null) {
      body = _LoadingSkeleton(aspectRatio: aspectRatio);
    } else {
      body = _ReadyImage(png: bytes, onZoom: onZoom);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      // 底色疊在 dialog 表面上，與兩種主題的分享卡底色（surfaceBackground）都不同，圖片邊緣才看得出來。
      child: ColoredBox(
        color: tokens.textPrimary.withValues(alpha: 0.07),
        child: body,
      ),
    );
  }
}

/// 已完成狀態：整張圖縮放至預覽框內置中，點擊或右上角放大鈕開啟放大檢視。
class _ReadyImage extends StatelessWidget {
  /// 建立已完成狀態。
  const _ReadyImage({required this.png, required this.onZoom});

  /// 預覽用 PNG。
  final Uint8List png;

  /// 開啟放大檢視。
  final VoidCallback onZoom;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = _containedSize(pngAspectRatio(png), constraints.biggest);
        if (fitted.isEmpty || !fitted.isFinite) return const SizedBox.shrink();
        return Stack(
          children: [
            Center(
              child: MouseRegion(
                cursor: SystemMouseCursors.zoomIn,
                child: GestureDetector(
                  onTap: onZoom,
                  child: _PreviewFrame(
                    child: Image.memory(
                      png,
                      width: fitted.width,
                      height: fitted.height,
                      cacheWidth: (fitted.width * dpr).round(),
                      gaplessPlayback: true,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: AppSpacing.xs,
              right: AppSpacing.xs,
              child: IconButton(
                icon: const Icon(Icons.zoom_in),
                tooltip: AppLocalizations.of(context)!.shareImagePreviewZoom,
                onPressed: onZoom,
                // 與全螢幕放大檢視的控制鈕同款：深色半透明圓底加白色圖示，深淺卡片都看得清楚。
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.4),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 失敗狀態：錯誤圖示、說明文字與重試鈕。
class _FailedBody extends StatelessWidget {
  /// 建立失敗狀態。
  const _FailedBody({required this.onRetry});

  /// 重試。
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final tokens = Theme.of(context).gacha;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: tokens.textPrimary),
            const SizedBox(height: AppSpacing.s),
            Text(l.shareImagePreviewFailed, textAlign: TextAlign.center),
            TextButton(onPressed: onRetry, child: Text(l.actionRetry)),
          ],
        ),
      ),
    );
  }
}

/// 產生中骨架：脈動的佔位區塊，中央疊「產生中」膠囊。
class _LoadingSkeleton extends StatefulWidget {
  /// 建立產生中骨架。
  const _LoadingSkeleton({required this.aspectRatio});

  /// 佔位區塊的寬高比（寬／高）；骨架以 contain 方式置中於預覽框內。
  final double aspectRatio;

  @override
  State<_LoadingSkeleton> createState() => _LoadingSkeletonState();
}

/// State for [_LoadingSkeleton]；驅動脈動動畫並依減少動態效果設定停用。
class _LoadingSkeletonState extends State<_LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  /// 驅動脈動透明度的控制器。
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).gacha;
    // 骨架佔的框與完成後的圖片相同（contain、置中），切換時不跳動。
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitted = _containedSize(widget.aspectRatio, constraints.biggest);
        if (fitted.isEmpty || !fitted.isFinite) return const SizedBox.shrink();
        return Center(
          child: _PreviewFrame(
            child: SizedBox(
              width: fitted.width,
              height: fitted.height,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  FadeTransition(
                    opacity: Tween<double>(
                      begin: 0.45,
                      end: 1,
                    ).animate(_controller),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.textPrimary.withValues(alpha: 0.08),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: tokens.surfaceBackground.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.m,
                        vertical: AppSpacing.s,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: AppSpacing.s),
                          Flexible(
                            child: Text(
                              AppLocalizations.of(
                                context,
                              )!.shareImagePreviewGenerating,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
