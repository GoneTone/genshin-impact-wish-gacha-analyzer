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

    test('名稱與網域為米遊宇宙共研社', () {
      expect(TeamInfo.name, '米遊宇宙共研社 MiYouverse Lab');
      for (final url in [
        TeamInfo.websiteUrl,
        TeamInfo.facebookUrl,
        TeamInfo.discordUrl,
        TeamInfo.lineUrl,
      ]) {
        expect(Uri.parse(url).host, 'miyouverse.reh.tw');
      }
    });

    test('lineUrl 是 https URL', () {
      final uri = Uri.parse(TeamInfo.lineUrl);
      expect(uri.scheme, 'https');
      expect(uri.host, isNotEmpty);
    });
  });
}
