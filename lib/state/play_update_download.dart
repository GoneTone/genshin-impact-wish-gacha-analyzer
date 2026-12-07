import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/services/play_update.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_download_phase.dart';

/// 管理 Google Play 彈性更新的下載與安裝。
class PlayUpdateDownloadNotifier extends Notifier<UpdateDownloadPhase> {
  /// 此類別的 logger。
  static final _log = Logger('release');

  /// 本 process 的 [start] 是否正在進行；進行中的下載不由 [syncWithPlay] 倒退。
  bool _starting = false;

  /// 下載中／已下載更新的版本 tag。
  String? _tag;

  /// 下載中／已下載更新的版本 tag（例如 `v1.11.0`）；Play 版本代碼換算不出 tag 時為 null。
  ///
  /// 一律在改變階段前設定，聽階段變化的畫面讀到的就是新版本。
  String? get tag => _tag;

  @override
  UpdateDownloadPhase build() => UpdateDownloadPhase.idle;

  /// 開始下載 [tag] 版本；已在下載或已下載完時不重複觸發。
  Future<void> start({String? tag}) async {
    if (state != UpdateDownloadPhase.idle &&
        state != UpdateDownloadPhase.failed) {
      return;
    }
    _tag = tag;
    state = UpdateDownloadPhase.downloading;
    _starting = true;
    _log.info('play flexible update start tag=$tag');
    final gateway = ref.read(playUpdateGatewayProvider);
    var result = PlayDownloadResult.failed;
    try {
      // 已下載完或不允許彈性更新時 plugin 不會啟動流程，也永遠不回覆，所以先重查再決定。
      final info = await gateway.check();
      if (info.downloaded) {
        result = PlayDownloadResult.downloaded;
      } else if (!info.flexibleAllowed) {
        _log.warning(
          'play flexible update not allowed '
          'availability=${info.updateAvailability.name} '
          'installStatus=${info.installStatus.name}',
        );
      } else {
        result = await gateway.downloadFlexible();
      }
    } catch (e, st) {
      _log.warning('play flexible update threw', e, st);
    }
    _log.info('play flexible update result=${result.name}');
    _starting = false;
    state = switch (result) {
      PlayDownloadResult.downloaded => UpdateDownloadPhase.downloaded,
      PlayDownloadResult.denied => UpdateDownloadPhase.idle,
      PlayDownloadResult.failed => UpdateDownloadPhase.failed,
    };
  }

  /// 使用者收起失敗提示：failed 時回到 idle，其他階段不動。
  void dismissFailure() {
    if (state == UpdateDownloadPhase.failed) state = UpdateDownloadPhase.idle;
  }

  /// 依 Play 回報的進度同步狀態（例如重新開啟 App 時接續之前開始的更新）；[tag] 為 Play 上新版的 tag。
  ///
  /// 接續中的下載若 Play 已不再回報下載中（失敗、取消等）就倒回 idle；
  /// 本 process 由 [start] 開始的下載則交給 [start] 收尾，不在這裡倒退。
  ///
  /// shortcut: plugin 的進度事件只在本 process 呼叫過 startFlexibleUpdate 後才會送出，
  /// 所以接續中的下載要等下次檢查（手動檢查或下次啟動）才會變成 downloaded 或倒回 idle。
  /// 若 plugin 改成啟動就註冊監聽，再改用 installUpdateListener。
  void syncWithPlay(PlayUpdateInfo info, {String? tag}) {
    if (info.downloaded) {
      _tag = tag;
      state = UpdateDownloadPhase.downloaded;
    } else if (info.downloading) {
      _tag = tag;
      if (state == UpdateDownloadPhase.idle ||
          state == UpdateDownloadPhase.failed) {
        state = UpdateDownloadPhase.downloading;
      }
    } else if (state == UpdateDownloadPhase.downloading && !_starting) {
      _log.info(
        'play flexible update no longer in progress '
        'installStatus=${info.installStatus.name}, back to idle',
      );
      state = UpdateDownloadPhase.idle;
    }
  }

  /// 安裝已下載的更新；失敗只記 log，狀態維持不變。
  ///
  /// plugin 的 completeFlexibleUpdate 成功時不會回覆（App 直接重新啟動），
  /// 所以這裡只會收到前置條件不符（例如未先 check）之類的例外。
  Future<void> install() async {
    _log.info('play flexible update install');
    try {
      await ref.read(playUpdateGatewayProvider).completeFlexible();
    } catch (e, st) {
      _log.warning('play flexible update install failed', e, st);
    }
  }
}

/// 彈性更新下載狀態的 provider。
final playUpdateDownloadProvider =
    NotifierProvider<PlayUpdateDownloadNotifier, UpdateDownloadPhase>(
      PlayUpdateDownloadNotifier.new,
    );
