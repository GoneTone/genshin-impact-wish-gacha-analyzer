import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/share/share_image_preview.dart';

/// 產生 [w]×[h] 的純色 PNG。
Future<Uint8List> _png(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF336699),
  );
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Widget _host(Widget child, {MediaQueryData? media}) {
  final app = MaterialApp(
    theme: buildDarkTheme(),
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('zh'),
    home: Scaffold(body: SizedBox(width: 400, height: 600, child: child)),
  );
  return media == null ? app : MediaQuery(data: media, child: app);
}

AppLocalizations _l(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(ShareImagePreview)))!;

void main() {
  testWidgets('pngAspectRatio reads IHDR', (tester) async {
    final png = (await tester.runAsync(() => _png(30, 60)))!;
    expect(pngAspectRatio(png), 0.5);
  });

  testWidgets('loading shows skeleton and generating label', (tester) async {
    await tester.pumpWidget(
      _host(
        ShareImagePreview(
          png: null,
          failed: false,
          aspectRatio: kShareCardDefaultAspectRatio,
          onRetry: () {},
          onZoom: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text(_l(tester).shareImagePreviewGenerating), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('ready shows image and zoom tap calls onZoom', (tester) async {
    final png = (await tester.runAsync(() => _png(30, 60)))!;
    var zoom = 0;
    await tester.pumpWidget(
      _host(
        ShareImagePreview(
          png: png,
          failed: false,
          aspectRatio: 0.5,
          onRetry: () {},
          onZoom: () => zoom++,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byType(Image));
    expect(zoom, 1);
    final tooltip = _l(tester).shareImagePreviewZoom;
    expect(find.byTooltip(tooltip), findsOneWidget);
    await tester.tap(find.byTooltip(tooltip));
    expect(zoom, 2);

    final button = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.zoom_in),
    );
    final bg = button.style?.backgroundColor?.resolve({});
    expect(bg, isNotNull);
    expect(bg, Colors.black.withValues(alpha: 0.4));
    expect(button.style?.foregroundColor?.resolve({}), Colors.white);
  });

  testWidgets('loading block contrasts with preview background', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        ShareImagePreview(
          png: null,
          failed: false,
          aspectRatio: 0.5,
          onRetry: () {},
          onZoom: () {},
        ),
      ),
    );
    await tester.pump();
    final tokens = Theme.of(
      tester.element(find.byType(ShareImagePreview)),
    ).gacha;
    final block = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((d) => d.decoration)
        .whereType<BoxDecoration>()
        .map((d) => d.color)
        .whereType<Color>();
    expect(block, contains(tokens.textPrimary.withValues(alpha: 0.08)));
  });

  // 預覽框 400×600：比值 0.75 時 400×533.3 置中於垂直方向；0.5 時 300×600 置中於水平方向。
  for (final (ratio, size) in const [
    (0.75, Size(400, 400 / 0.75)),
    (0.5, Size(300, 600)),
  ]) {
    testWidgets('loading skeleton is contained and centered at $ratio', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          ShareImagePreview(
            png: null,
            failed: false,
            aspectRatio: ratio,
            onRetry: () {},
            onZoom: () {},
          ),
        ),
      );
      await tester.pump();
      final skeleton = tester.getRect(
        find.descendant(
          of: find.byType(ShareImagePreview),
          matching: find.byType(FadeTransition),
        ),
      );
      final pane = tester.getRect(find.byType(ShareImagePreview));
      expect(skeleton.width, moreOrLessEquals(size.width));
      expect(skeleton.height, moreOrLessEquals(size.height));
      expect(skeleton.center.dx, moreOrLessEquals(pane.center.dx));
      expect(skeleton.center.dy, moreOrLessEquals(pane.center.dy));
    });
  }

  // 預覽框 400×600：高圖 30×90 → 200×600；寬圖 90×30 → 400×133.3；皆置中、不捲動、不變形。
  for (final (w, h, size) in const [
    (30, 90, Size(200, 600)),
    (90, 30, Size(400, 400 / 3)),
  ]) {
    testWidgets('ready ${w}x$h fits whole image centered', (tester) async {
      final png = (await tester.runAsync(() => _png(w, h)))!;
      await tester.pumpWidget(
        _host(
          ShareImagePreview(
            png: png,
            failed: false,
            aspectRatio: w / h,
            onRetry: () {},
            onZoom: () {},
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump();
      final image = tester.getRect(find.byType(Image));
      final pane = tester.getRect(find.byType(ShareImagePreview));
      expect(image.width, moreOrLessEquals(size.width));
      expect(image.height, moreOrLessEquals(size.height));
      expect(image.width / image.height, moreOrLessEquals(w / h));
      expect(image.center.dx, moreOrLessEquals(pane.center.dx));
      expect(image.center.dy, moreOrLessEquals(pane.center.dy));
      expect(find.byType(Scrollable), findsNothing);
    });
  }

  for (final ready in [true, false]) {
    testWidgets('zero-size pane does not throw (ready=$ready)', (tester) async {
      final png = ready ? (await tester.runAsync(() => _png(30, 60)))! : null;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDarkTheme(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh'),
          home: Center(
            child: SizedBox.shrink(
              child: ShareImagePreview(
                png: png,
                failed: false,
                aspectRatio: 0.5,
                onRetry: () {},
                onZoom: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pane is distinct from card bg; image and skeleton framed', (
    tester,
  ) async {
    final png = (await tester.runAsync(() => _png(30, 60)))!;
    Widget preview(Uint8List? bytes) => _host(
      ShareImagePreview(
        png: bytes,
        failed: false,
        aspectRatio: 0.5,
        onRetry: () {},
        onZoom: () {},
      ),
    );
    Finder frames() => find.descendant(
      of: find.byType(ShareImagePreview),
      matching: find.byType(DecoratedBox),
    );
    Iterable<BoxDecoration> decorations() => tester
        .widgetList<DecoratedBox>(frames())
        .map((d) => d.decoration)
        .whereType<BoxDecoration>();

    await tester.pumpWidget(preview(null));
    await tester.pump();
    final tokens = Theme.of(
      tester.element(find.byType(ShareImagePreview)),
    ).gacha;
    final pane = tester.widgetList<ColoredBox>(
      find.descendant(
        of: find.byType(ShareImagePreview),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(pane.map((c) => c.color), isNot(contains(tokens.surfaceBackground)));
    final skeletonBorders = decorations()
        .map((d) => d.border)
        .whereType<Border>()
        .toList();
    expect(skeletonBorders, hasLength(1));
    expect(skeletonBorders.single.top.color, tokens.borderEmphasis);
    expect(skeletonBorders.single.top.width, 1);

    await tester.pumpWidget(preview(png));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    final imageBorders = decorations()
        .map((d) => d.border)
        .whereType<Border>()
        .toList();
    expect(imageBorders.single.top.color, tokens.borderEmphasis);
    expect(decorations().any((d) => (d.boxShadow ?? []).isNotEmpty), isTrue);
    final image = tester.getRect(find.byType(Image));
    expect(image.width / image.height, moreOrLessEquals(0.5));
  });

  testWidgets('failed shows retry', (tester) async {
    var retry = 0;
    var zoom = 0;
    await tester.pumpWidget(
      _host(
        ShareImagePreview(
          png: null,
          failed: true,
          aspectRatio: 0.5,
          onRetry: () => retry++,
          onZoom: () => zoom++,
        ),
      ),
    );
    await tester.pump();
    final l = _l(tester);
    expect(find.text(l.shareImagePreviewFailed), findsOneWidget);
    await tester.tap(find.text(l.actionRetry));
    expect(retry, 1);
    await tester.tapAt(const Offset(10, 10));
    expect(zoom, 0);
  });

  testWidgets('reduced motion stops pulse', (tester) async {
    await tester.pumpWidget(
      _host(
        ShareImagePreview(
          png: null,
          failed: false,
          aspectRatio: 0.5,
          onRetry: () {},
          onZoom: () {},
        ),
        media: const MediaQueryData(disableAnimations: true),
      ),
    );
    await tester.pump();
    double opacity() => tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(ShareImagePreview),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;
    final before = opacity();
    await tester.pump(const Duration(seconds: 2));
    expect(opacity(), before);
  });
}
