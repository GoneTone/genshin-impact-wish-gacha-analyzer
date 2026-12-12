import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';

/// 遊戲版本識別碼，順序即畫面上的排列順序。
enum GameVersionId {
  /// 鳴潮喚取卡池分析。
  wuwa,

  /// 原神祈願卡池分析。
  genshin,
}

/// 同一位開發者製作的一個遊戲版本（各姐妹專案這份清單內容一致）。
class GameVersion {
  /// 建立 [GameVersion]。
  const GameVersion({
    required this.id,
    required this.name,
    required this.githubUrl,
    required this.playPackage,
    required this.windowsAppId,
    required this.windowsExeName,
    required this.iconAsset,
  });

  /// 識別碼。
  final GameVersionId id;

  /// 取在地化 App 名稱。
  final String Function(AppLocalizations l) name;

  /// GitHub repo 網址。
  final String githubUrl;

  /// Android 套件名稱（Google Play 與安裝偵測共用）。
  final String playPackage;

  /// Windows 安裝程式（Inno Setup）的 AppId。
  final String windowsAppId;

  /// Windows 主程式執行檔名。
  final String windowsExeName;

  /// App 圖示資源路徑。
  final String iconAsset;

  /// GitHub repo 頁面。
  Uri get githubUri => Uri.parse(githubUrl);

  /// Google Play 商店頁面。
  Uri get playUri =>
      Uri.parse('https://play.google.com/store/apps/details?id=$playPackage');

  /// Windows 版下載頁（最新 release）。
  Uri get windowsDownloadUri => Uri.parse('$githubUrl/releases/latest');
}

/// 鳴潮的在地化 App 名稱（const 清單需要 top-level function）。
String _wuwaName(AppLocalizations l) => l.gameNameWuwa;

/// 原神的在地化 App 名稱（const 清單需要 top-level function）。
String _genshinName(AppLocalizations l) => l.gameNameGenshin;

/// 所有遊戲版本（含本 App），順序固定。新增遊戲時各姐妹專案都要補同一筆。
const List<GameVersion> kGameVersions = [
  GameVersion(
    id: GameVersionId.wuwa,
    name: _wuwaName,
    githubUrl:
        'https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer',
    playPackage: 'tw.reh.wuwa.gacha',
    windowsAppId: '{27F3CD23-7E15-4570-8EBB-79D2801C9C85}',
    windowsExeName: 'wuthering_waves_convene_gacha_analyzer.exe',
    iconAsset: 'assets/game_versions/wuwa.png',
  ),
  GameVersion(
    id: GameVersionId.genshin,
    name: _genshinName,
    githubUrl: 'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer',
    playPackage: 'tw.reh.genshin.gacha',
    windowsAppId: '{50C50DF7-CB14-4D51-9618-0E5116DDA065}',
    windowsExeName: 'genshin_impact_wish_gacha_analyzer.exe',
    iconAsset: 'assets/game_versions/genshin.png',
  ),
];

/// 本 App 在 [kGameVersions] 中的那一筆。
GameVersion get currentGameVersion =>
    kGameVersions.firstWhere((v) => v.githubUrl == AppRepo.githubUrl);

/// 本 App 以外的遊戲版本，順序同 [kGameVersions]。
List<GameVersion> get otherGameVersions =>
    kGameVersions.where((v) => v.githubUrl != AppRepo.githubUrl).toList();
