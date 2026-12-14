import 'package:genshin_impact_wish_gacha_analyzer/services/android/log_access_resolver.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/update_error.dart';

export 'package:genshin_impact_wish_gacha_analyzer/state/update_error.dart';

/// 更新進度狀態：準備中、等待捕獲、拉取中、完成、失敗。
sealed class UpdateProgress {
  const UpdateProgress();
}

/// 準備階段（啟動更新、檢查快取 URL 前）。
class Preparing extends UpdateProgress {
  /// 建立 [Preparing]。
  const Preparing();
}

/// 正在統一卡池記錄的資料語言（「立即轉換資料語言」期間）。
class ConvertingDataLanguage extends UpdateProgress {
  /// 建立 [ConvertingDataLanguage]。
  const ConvertingDataLanguage();
}

/// 等待 MITM 捕獲或遊戲網頁快取（Android 為系統記錄）取得祈願 URL。
class WaitingForCapture extends UpdateProgress {
  /// 建立 [WaitingForCapture]；[isFallback] 表示 auth 過期後的二次捕獲。
  const WaitingForCapture({
    this.isFallback = false,
    this.checkingLogAccess = false,
    this.captureUnavailable = false,
    this.gameDirMissing = false,
    this.logAccessUnavailable,
    this.logConnectionLost = false,
    this.credentialReady = false,
    this.rootDenied = false,
    this.gamePackage,
  });

  /// Android「開啟原神」要開的套件名稱；還沒決定或查不到時為 null。
  final String? gamePackage;

  /// 是否為 auth 過期後的二次捕獲。
  final bool isFallback;

  /// Android 正在判斷能不能自動讀取遊戲記錄；判斷完成前不引導玩家開遊戲，免得進遊戲後才發現要回來設定。
  final bool checkingLogAccess;

  /// true 表示攔截程式沒能運作（例如根憑證被拒絕、連接埠被佔用），目前只靠遊戲網頁快取偵測。
  final bool captureUnavailable;

  /// [captureUnavailable] 時是否也找不到遊戲資料夾（沒有快取可讀，需請使用者選資料夾）。
  final bool gameDirMissing;

  /// Android 沒有自動讀取遊戲記錄的方式時的原因（畫面改為只提供手動輸入）；可以自動讀取時為 null。
  final LogAccessUnavailable? logAccessUnavailable;

  /// Android 等待中與無線偵錯的連線中斷、正在重試（不中斷等待，只顯示提示）。
  final bool logConnectionLost;

  /// Android 已取得祈願紀錄網址，等玩家切回本 App 才開始抓資料（背景時網路會被系統擋）。
  final bool credentialReady;

  /// Android 沒有自動讀取方式時，裝置有 root 但本 App 沒拿到授權（提示到 root 工具允許）。
  final bool rootDenied;
}

/// 正在拉取指定 banner 的紀錄。
class FetchingBanner extends UpdateProgress {
  /// 建立 [FetchingBanner]。
  const FetchingBanner({
    required this.gachaType,
    required this.displayName,
    required this.pageIndex,
    required this.newRecordsSoFar,
  });

  /// 正在拉取的 gacha_type。
  final String gachaType;

  /// 顯示用的 banner 名稱 i18n key。
  final String displayName;

  /// 目前拉取的頁碼（從 1 開始）。
  final int pageIndex;

  /// 到目前為止累積的新紀錄數。
  final int newRecordsSoFar;
}

/// 帳號批次匯入的結果摘要。
class ImportResult {
  /// 建立 [ImportResult]。
  const ImportResult({
    required this.successAccounts,
    required this.addedRecords,
    required this.duplicateRecords,
    required this.failedUids,
  });

  /// 成功匯入的帳號數。
  final int successAccounts;

  /// 合併後新增的記錄數（備份中 id 本機原本沒有的）。
  final int addedRecords;

  /// 合併時已存在而略過的記錄數（備份中 id 本機原本就有的）。
  final int duplicateRecords;

  /// 匯入失敗的 UID 列表。
  final List<String> failedUids;
}

/// 更新完成。
class UpdateCompleted extends UpdateProgress {
  /// 建立 [UpdateCompleted]。
  const UpdateCompleted({
    required this.totalNewRecords,
    required this.failedBanners,
    required this.updatedAt,
    required this.hoYoWikiImagesDownloaded,
    this.importSummary,
    this.hoyoWikiEntriesRefreshed,
    this.hoyoWikiStaleItemsPruned = 0,
    this.wirelessDebuggingLeftOn = false,
    this.fromRecordUpdate = false,
    this.retentionGapBanners = const [],
  });

  /// 本次更新新增的總紀錄數（update 流程用；import 流程為 0）。
  final int totalNewRecords;

  /// 拉取失敗的 banner 名稱 key 列表。
  final List<String> failedBanners;

  /// 更新完成時間（UTC）。
  final DateTime updatedAt;

  /// 本次補抓 HoYoWiki 圖片成功寫入磁碟的張數（icon + header 各算一張）。
  /// 既有圖檔已存在不重抓的不算；只計入本次新下載成功的張數。
  final int hoYoWikiImagesDownloaded;

  /// 匯入流程的結果摘要；非 import 入口為 null。
  final ImportResult? importSummary;

  /// 非 null 表示這是「更新物品資料」流程的完成；值為本次成功刷新 metadata 的
  /// 相異物品數。UI 據此改顯示物品資料摘要（已更新 M 個物品）而非紀錄摘要。
  final int? hoyoWikiEntriesRefreshed;

  /// 「更新物品資料」流程中本次被清理掉殘留語言的相異物品數（pageByLang 有縮減者）。
  /// 0 表示無殘留可清；UI 僅在 > 0 時顯示清理提醒行。其他流程恆為 0。
  final int hoyoWikiStaleItemsPruned;

  /// Android 手動開關模式：照規則該關掉無線偵錯但沒有權限關，完成畫面提示玩家自行關閉。
  final bool wirelessDebuggingLeftOn;

  /// 是否來自「更新祈願紀錄」流程；匯入、更新物品資料、重抓圖片等流程為 false。
  final bool fromRecordUpdate;

  /// 超過官方保留期未抓取、中間可能缺少記錄的 banner 名稱 key 列表（見 `hasRetentionGap`）。
  final List<String> retentionGapBanners;
}

/// 更新失敗。
class UpdateFailed extends UpdateProgress {
  /// 建立 [UpdateFailed]，[error] 為對應的錯誤類型。
  const UpdateFailed(this.error);

  /// 更新失敗的錯誤類型。
  final UpdateError error;
}

/// HoYoWiki 補圖階段的子步驟。
enum HoYoWikiPhase {
  /// 搜尋物品的 entry_page_id（HoYoWiki search API）。
  searching,

  /// 抓取物品詳情（HoYoWiki entry_page API）。
  fetchingEntries,

  /// 下載 icon 與 header 圖檔。
  downloading,
}

/// 主資料抓取完成後，正在補齊各物品的 HoYoWiki 圖示。
class FetchingHoYoWiki extends UpdateProgress {
  /// 建立 [FetchingHoYoWiki]。
  const FetchingHoYoWiki({
    required this.phase,
    required this.doneCount,
    required this.totalCount,
  });

  /// 目前所在的子步驟。
  final HoYoWikiPhase phase;

  /// 該子步驟目前已完成的工作項數。
  final int doneCount;

  /// 該子步驟的總工作項數。
  final int totalCount;
}
