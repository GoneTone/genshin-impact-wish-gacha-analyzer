import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/sister_apps.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';

/// 提供 [SisterApps]，測試可 override。
final sisterAppsProvider = Provider<SisterApps>(
  (ref) => SisterApps(isAndroid: ref.watch(isAndroidProvider)),
);

/// 遊戲版本在這台裝置上的安裝狀態與版本號；invalidate 即重新偵測。
final gameInstallStatusProvider = FutureProvider.autoDispose
    .family<InstallStatus, GameVersion>(
      (ref, v) => ref.watch(sisterAppsProvider).installStatus(v),
    );
