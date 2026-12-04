/// 團隊資訊與社群連結常數。
///
/// 對齊舊版 (master) `src/store/index.js` 中的
/// configs.team / configs.app.githubUrl，從環境變數搬到 dart 常數。
class TeamInfo {
  /// 防止外部實例化。
  const TeamInfo._();

  /// 團隊顯示名稱。
  static const String name = '米遊宇宙共研社 MiYouverse Lab';

  /// 官方網站 URL。
  static const String websiteUrl = 'https://miyouverse.reh.tw/';

  /// Facebook 粉絲頁 URL。
  static const String facebookUrl = 'https://miyouverse.reh.tw/facebook';

  /// Discord 伺服器 URL。
  static const String discordUrl = 'https://miyouverse.reh.tw/discord';

  /// LINE 社群 URL。
  static const String lineUrl = 'https://miyouverse.reh.tw/line';

  /// 設定頁「關於」區塊的團隊橫幅圖檔。
  static const String bannerAsset = 'assets/banners/miyouverse_banner.png';
}
