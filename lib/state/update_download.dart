import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/play_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/play_update_download.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download_phase.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/windows_update.dart';

export 'package:genshin_impact_wish_gacha_analyzer/state/update_download_phase.dart';

/// 目前平台的新版下載狀態：Android 為 Play 彈性更新，其他平台為 Windows 安裝檔。
final updateDownloadPhaseProvider = Provider.autoDispose<UpdateDownloadPhase>(
  (ref) => ref.watch(isAndroidProvider)
      ? ref.watch(playUpdateDownloadProvider)
      : ref.watch(windowsUpdateProvider),
);

/// 目前平台的新版下載進度；沒有進行中的下載時為 null。
///
/// autoDispose：沒有畫面顯示進度時要一併放掉 Play 的進度 stream，下次下載才不會沿用舊百分比。
final updateDownloadProgressProvider =
    Provider.autoDispose<UpdateDownloadProgress?>(
      (ref) => ref.watch(isAndroidProvider)
          ? ref.watch(playDownloadProgressProvider).value
          : ref.watch(windowsUpdateProgressProvider),
    );
