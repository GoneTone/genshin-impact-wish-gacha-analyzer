// 測試刻意讀舊版 Material 的 Theme／MaterialLocalizations，確認橋接有傳下去。
// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart' as legacy;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/app_theme.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/legacy_material_bridge.dart';

void main() {
  /// 在包了 [LegacyMaterialBridge] 的 App 底下以 [locale] 取得舊版 Material 的 context。
  Future<BuildContext> pumpBridged(WidgetTester tester, Locale locale) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkTheme(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        builder: (context, child) => LegacyMaterialBridge(child: child!),
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return captured;
  }

  testWidgets('舊版套件讀到的 Theme 與 App 主題一致', (tester) async {
    final context = await pumpBridged(tester, const Locale('en'));
    final app = buildDarkTheme().colorScheme;
    final legacyScheme = legacy.Theme.of(context).colorScheme;
    expect(legacyScheme.brightness, Brightness.dark);
    expect(legacyScheme.primary, app.primary);
    expect(legacyScheme.surface, app.surface);
  });

  testWidgets('裸 zh 時舊版 MaterialLocalizations 給繁中', (tester) async {
    final context = await pumpBridged(tester, const Locale('zh'));
    expect(legacy.MaterialLocalizations.of(context).copyButtonLabel, '複製');
  });
}
