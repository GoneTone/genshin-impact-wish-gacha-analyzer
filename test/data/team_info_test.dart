import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/team_info.dart';

void main() {
  group('TeamInfo constants', () {
    test('name 非空', () {
      expect(TeamInfo.name, isNotEmpty);
    });

    test('websiteUrl 是 https URL', () {
      final uri = Uri.parse(TeamInfo.websiteUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, isNotEmpty);
    });

    test('facebookUrl 是 https URL', () {
      final uri = Uri.parse(TeamInfo.facebookUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, isNotEmpty);
    });

    test('discordUrl 是 https URL', () {
      final uri = Uri.parse(TeamInfo.discordUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, isNotEmpty);
    });

    test('社群連結都與官網同網域', () {
      final host = Uri.parse(TeamInfo.websiteUrl).host;
      for (final url in [
        TeamInfo.facebookUrl,
        TeamInfo.discordUrl,
        TeamInfo.lineUrl,
      ]) {
        expect(Uri.parse(url).host, host, reason: url);
      }
    });

    test('bannerAsset 已打包進 App', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final data = await rootBundle.load(TeamInfo.bannerAsset);
      expect(data.lengthInBytes, greaterThan(0));
    });

    test('lineUrl 是 https URL', () {
      final uri = Uri.parse(TeamInfo.lineUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, isNotEmpty);
    });
  });
}
