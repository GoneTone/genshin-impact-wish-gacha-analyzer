import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/sister_apps.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';

/// 提供 [SisterApps]，測試可 override。
final sisterAppsProvider = Provider<SisterApps>(
  (ref) => SisterApps(isAndroid: ref.watch(isAndroidProvider)),
);

/// 遊戲版本是否安裝在這台裝置上；invalidate 即重新偵測。
final gameInstalledProvider = FutureProvider.autoDispose
    .family<bool, GameVersion>(
      (ref, v) => ref.watch(sisterAppsProvider).isInstalled(v),
    );
