// 本檔集中所有對已 deprecated 的舊版 Material／Cupertino 與其在地化 delegate 的
// 引用；等所有依賴都改用 material_ui／cupertino_ui 後整個檔案刪掉即可。
// ignore_for_file: deprecated_member_use

import 'package:flutter/cupertino.dart' as legacy_cupertino;
import 'package:flutter/material.dart' as legacy_material;
import 'package:flutter_localizations/flutter_localizations.dart'
    as legacy_l10n;
import 'package:material_ui/material_ui.dart';

import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';

/// 舊版 Material／Cupertino 的在地化 delegate，裸 `zh` 同樣改載繁中。
const List<LocalizationsDelegate<dynamic>> _legacyLocalizationsDelegates = [
  BareZhAsHantDelegate<legacy_material.MaterialLocalizations>(
    legacy_l10n.GlobalMaterialLocalizations.delegate,
  ),
  BareZhAsHantDelegate<legacy_cupertino.CupertinoLocalizations>(
    legacy_l10n.GlobalCupertinoLocalizations.delegate,
  ),
  legacy_l10n.GlobalWidgetsLocalizations.delegate,
];

/// 把 App 的主題與在地化轉給仍 import `package:flutter/material.dart` 的第三方套件
/// （fl_chart、flutter_html、markdown_widget、google_mobile_ads 等）；包在
/// `MaterialApp.builder` 裡。
///
/// 不加這層的話，這些套件的 `Theme.of` 會拿到舊版預設主題，markdown_widget 的
/// `SelectionArea` 選單也找不到 `MaterialLocalizations`。
class LegacyMaterialBridge extends StatelessWidget {
  /// 建立 [LegacyMaterialBridge]。
  const LegacyMaterialBridge({super.key, required this.child});

  /// App 內容（`MaterialApp.builder` 給的 Navigator）。
  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialUiCompatibilityBridge(
    delegates: _legacyLocalizationsDelegates,
    child: child,
  );
}
