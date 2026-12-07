/// Windows 安裝程式（Inno Setup）的固定識別資訊。
class WindowsInstaller {
  /// 防止外部實例化。
  const WindowsInstaller._();

  /// 安裝程式的 AppId；須與 `scripts/build_installer/installer.iss` 的 `MyAppId` 一致。
  static const String appId = '{50C50DF7-CB14-4D51-9618-0E5116DDA065}';

  /// 主程式執行檔名；須與 `installer.iss` 的 `MyAppExeName` 一致。
  static const String exeName = 'genshin_impact_wish_gacha_analyzer.exe';

  /// 版本 [version] 的安裝檔檔名；須與 `installer.iss` 的 `OutputBaseFilename`（加 `.exe`）一致。
  static String fileName(String version) =>
      'Genshin_Impact_Wish_Gacha_Analyzer-Setup-$version.exe';
}
