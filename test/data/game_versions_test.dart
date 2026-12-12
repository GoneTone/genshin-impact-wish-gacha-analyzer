import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/game_versions.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/windows_installer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('current version is this app', () {
    expect(currentGameVersion.githubUrl, AppRepo.githubUrl);
    expect(currentGameVersion.windowsAppId, WindowsInstaller.appId);
    expect(currentGameVersion.windowsExeName, WindowsInstaller.exeName);
    expect(currentGameVersion.playPackage, 'tw.reh.genshin.gacha');
  });

  test('list order is fixed and others exclude self', () {
    expect(kGameVersions.map((v) => v.id), [
      GameVersionId.wuwa,
      GameVersionId.genshin,
    ]);
    expect(otherGameVersions, isNot(contains(currentGameVersion)));
    expect(otherGameVersions, hasLength(kGameVersions.length - 1));
  });

  test('derived links follow the store and release conventions', () {
    final genshin = kGameVersions[1];
    expect(
      genshin.githubUri.toString(),
      'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer',
    );
    expect(
      genshin.playUri.toString(),
      'https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha',
    );
    expect(
      genshin.windowsDownloadUri.toString(),
      'https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/latest',
    );
    expect(genshin.windowsAppId, '{50C50DF7-CB14-4D51-9618-0E5116DDA065}');
    expect(genshin.windowsExeName, 'genshin_impact_wish_gacha_analyzer.exe');
  });

  test('every version icon is bundled', () async {
    for (final v in kGameVersions) {
      final data = await rootBundle.load(v.iconAsset);
      expect(data.lengthInBytes, greaterThan(0), reason: v.iconAsset);
    }
  });
}
