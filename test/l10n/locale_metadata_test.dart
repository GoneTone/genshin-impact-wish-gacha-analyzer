import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';

void main() {
  group('filterReleasedLocales', () {
    test('排除 fallback（nativeName == 模板）的 locale、保留模板與已翻譯', () {
      const template = Locale('zh');
      final names = <Locale, String>{
        const Locale('zh'): '繁體中文',
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'):
            '简体中文',
        const Locale('en'): 'English',
        const Locale('de'): '繁體中文', // 漏翻 localeNativeName → fallback
        const Locale.fromSubtags(languageCode: 'pt', countryCode: 'BR'):
            'Português',
        const Locale('pt'): '繁體中文', // 空殼 → fallback
      };

      final released = filterReleasedLocales(
        all: names.keys,
        template: template,
        templateNativeName: '繁體中文',
        nativeNameOf: (l) => names[l]!,
      );
      final tags = released.map((l) => l.toLanguageTag()).toSet();

      expect(tags, containsAll(<String>['zh', 'zh-Hans', 'en', 'pt-BR']));
      expect(tags, isNot(contains('de')));
      expect(tags, isNot(contains('pt')));
    });
  });

  group('AppLocalizations locale metadata', () {
    test('每個 supported locale 都能 load 且 localeNativeName 非空', () async {
      for (final locale in AppLocalizations.supportedLocales) {
        final l = await AppLocalizations.delegate.load(locale);
        expect(
          l.localeNativeName,
          isNotEmpty,
          reason: '${locale.toLanguageTag()} 的 localeNativeName 不能為空',
        );
      }
    });

    test('裸 zh（繁中）/ zh_Hans 的 localeTranslator 為空字串', () async {
      final zh = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(zh.localeTranslator, isEmpty);

      final hans = await AppLocalizations.delegate.load(
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
      expect(hans.localeTranslator, isEmpty);
    });

    test('裸 zh localeNativeName = "繁體中文"', () async {
      final zh = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(zh.localeNativeName, '繁體中文');
    });

    test('日文 localeNativeName = "日本語"', () async {
      final ja = await AppLocalizations.delegate.load(const Locale('ja'));
      expect(ja.localeNativeName, '日本語');
    });

    test('已釋出的 Portuguese 變體（pt 或 pt_BR）母語名都像葡萄牙文', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final metadata = container.read(localeMetadataProvider);
      final pt = metadata.entries.where((e) => e.key.startsWith('pt')).toList();
      expect(pt, isNotEmpty, reason: '應有某個 Portuguese 變體釋出');
      expect(
        pt.every((e) => e.value.nativeName.toLowerCase().contains('portugu')),
        isTrue,
        reason: '所有已釋出的 Portuguese 變體 nativeName 都應像葡萄牙文',
      );
    });

    test('裸 zh 提供全部 contributors keys（模板必填）', () async {
      final l = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(l.navContributors, isNotEmpty);
      expect(l.contributorsTitle, isNotEmpty);
      expect(l.contributorsSubtitle, isNotEmpty);
      expect(l.contributorsProjectLeader, isNotEmpty);
      expect(l.contributorsTesters, isNotEmpty);
      expect(l.contributorsGithubContributors, isNotEmpty);
      expect(l.contributorsTranslationReviewer, isNotEmpty);
      expect(l.contributorsTranslatedLanguages, isNotEmpty);
      expect(l.contributorsHelpTranslate, isNotEmpty);
      expect(l.contributorsProjectLicense, isNotEmpty);
    });

    test('supportedLocales 包含 zh / zh-Hans / en / ja / pt，且不含 zh-Hant', () {
      final tags = AppLocalizations.supportedLocales
          .map((l) => l.toLanguageTag())
          .toSet();
      expect(tags, contains('zh'));
      expect(tags, contains('zh-Hans'));
      expect(tags, isNot(contains('zh-Hant')));
      expect(tags, contains('en'));
      expect(tags, contains('ja'));
      expect(tags, contains('pt'));
    });

    test(
      'localeTranslatorLabel 帶 placeholder:每個 supported locale 都非空且含代入值',
      () async {
        for (final locale in AppLocalizations.supportedLocales) {
          final l = await AppLocalizations.delegate.load(locale);
          final out = l.localeTranslatorLabel('__TESTER__');
          expect(
            out,
            isNotEmpty,
            reason: '${locale.toLanguageTag()} 的 localeTranslatorLabel 不能為空',
          );
          expect(
            out,
            contains('__TESTER__'),
            reason:
                '${locale.toLanguageTag()} 的 localeTranslatorLabel 必須代入 {translator}',
          );
        }
      },
    );

    test('裸 zh（繁中）localeTranslatorLabel = "翻譯者：X"', () async {
      final zh = await AppLocalizations.delegate.load(const Locale('zh'));
      expect(zh.localeTranslatorLabel('X'), '翻譯者：X');
    });

    test('日文 localeTranslatorLabel = "翻訳者：X"', () async {
      final ja = await AppLocalizations.delegate.load(const Locale('ja'));
      expect(ja.localeTranslatorLabel('X'), '翻訳者：X');
    });
  });

  group('releasedLocalesProvider', () {
    test('保留模板 zh / zh-Hans 與主要已翻譯語言；空殼若存在則排除', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final released = container.read(releasedLocalesProvider);
      final tags = released.map((l) => l.toLanguageTag()).toSet();

      expect(tags, containsAll(<String>['zh', 'zh-Hans', 'en']));
      expect(tags, isNot(contains('zh-Hant')));

      final metadata = container.read(localeMetadataProvider);
      final zhName = metadata['zh']!.nativeName;
      final fallbackTags = metadata.entries
          .where((e) => e.key != 'zh' && e.value.nativeName == zhName)
          .map((e) => e.key)
          .toList();
      expect(fallbackTags, isEmpty, reason: '釋出清單不應含 fallback 成繁中的 locale');
    });
  });

  group('localeMetadataProvider', () {
    test('裸 zh（繁中）與 zh-Hans 都保留，空殼 fallback 被排除', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final metadata = container.read(localeMetadataProvider);
      final tags = metadata.keys.toSet();

      expect(tags, containsAll(<String>['zh', 'zh-Hans']));
      expect(tags, isNot(contains('zh-Hant')));
      expect(tags, containsAll(<String>['en', 'ja', 'es', 'fr', 'th', 'vi']));
    });

    test('每個保留的 locale 都有非空的 nativeName', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final metadata = container.read(localeMetadataProvider);
      for (final entry in metadata.entries) {
        expect(
          entry.value.nativeName,
          isNotEmpty,
          reason: '${entry.key} 的 nativeName 不能為空',
        );
      }
    });

    // 防呆：某語系若被部分翻譯（有 ≥1 則訊息故進 supportedLocales），
    // 但剛好漏翻 localeNativeName，gen-l10n 會 fallback 成範本（繁中）的
    // 顯示名，選單就會冒出第二個「繁體中文」。isNotEmpty 擋不到（fallback
    // 值非空），唯有檢查 nativeName 是否重複才能抓出來。
    test('各保留 locale 的 nativeName 互不重複', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final metadata = container.read(localeMetadataProvider);
      final byName = <String, List<String>>{};
      for (final entry in metadata.entries) {
        byName.putIfAbsent(entry.value.nativeName, () => []).add(entry.key);
      }
      final duplicated = {
        for (final e in byName.entries)
          if (e.value.length > 1) e.key: e.value,
      };
      expect(
        duplicated,
        isEmpty,
        reason:
            '以下 nativeName 被多個 locale 共用（疑似漏翻 localeNativeName '
            '而 fallback 成範本顯示名）：$duplicated',
      );
    });
  });

  group('localeListResolution', () {
    // 代表性 supportedLocales：裸 zh（繁中）、zh-Hans、單一 pt、其他 bare。
    const supported = <Locale>[
      Locale('en'),
      Locale('es'),
      Locale('fr'),
      Locale('ja'),
      Locale('pt'),
      Locale('th'),
      Locale('vi'),
      Locale('zh'),
      Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    ];

    test('zh-CN → zh-Hans（region 大陸映射到簡體）', () {
      final result = localeListResolution([
        const Locale('zh', 'CN'),
      ], supported);
      expect(
        result,
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
    });

    test('zh-SG / zh-MY → zh-Hans', () {
      expect(
        localeListResolution([const Locale('zh', 'SG')], supported),
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
      expect(
        localeListResolution([const Locale('zh', 'MY')], supported),
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
    });

    test('zh-TW / zh-HK / zh-MO → 裸 zh（繁體中文）', () {
      for (final region in ['TW', 'HK', 'MO']) {
        expect(
          localeListResolution([Locale('zh', region)], supported),
          const Locale('zh'),
          reason: 'zh-$region 應映射到裸 zh（繁中）',
        );
      }
    });

    test('zh-Hant-TW (帶 scriptCode) → 裸 zh（繁體中文）', () {
      final result = localeListResolution([
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hant',
          countryCode: 'TW',
        ),
      ], supported);
      expect(result, const Locale('zh'));
    });

    test(
      '[zh-Hant-TW, zh-Hans-CN]（Android 帶 scriptCode）→ 裸 zh，不被第二順位的簡中搶走',
      () {
        final result = localeListResolution([
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: 'TW',
          ),
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hans',
            countryCode: 'CN',
          ),
        ], supported);
        expect(result, const Locale('zh'));
      },
    );

    test('zh-Hant-HK → 裸 zh（繁體中文）', () {
      expect(
        localeListResolution([
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: 'HK',
          ),
        ], supported),
        const Locale('zh'),
      );
    });

    test('使用者偏好順序：[en-US, zh-Hant-TW] → null（en 先匹配到，尊重順序）', () {
      expect(
        localeListResolution([
          const Locale('en', 'US'),
          const Locale.fromSubtags(
            languageCode: 'zh',
            scriptCode: 'Hant',
            countryCode: 'TW',
          ),
        ], supported),
        isNull,
      );
    });

    test('en-US (其他語言) → null', () {
      expect(
        localeListResolution([const Locale('en', 'US')], supported),
        isNull,
      );
    });

    test('ja-JP / pt-BR (其他語言) → null', () {
      expect(
        localeListResolution([const Locale('ja', 'JP')], supported),
        isNull,
      );
      expect(
        localeListResolution([const Locale('pt', 'BR')], supported),
        isNull,
      );
    });

    test('清單外的 de-DE 排在支援的 ja-JP 前 → null（交給預設選 ja）', () {
      expect(
        localeListResolution([
          const Locale('de', 'DE'),
          const Locale('ja', 'JP'),
        ], supported),
        isNull,
      );
    });

    test('使用者偏好順序：[en-US, zh-CN] → null（en 先匹配到，尊重順序）', () {
      final result = localeListResolution([
        const Locale('en', 'US'),
        const Locale('zh', 'CN'),
      ], supported);
      expect(result, isNull);
    });

    test('系統的挪威文 nb／nn → App 的 no', () {
      const withNo = [...supported, Locale('no')];
      for (final user in const [
        Locale('nb', 'NO'),
        Locale('nb'),
        Locale('nn', 'NO'),
        Locale('nn'),
      ]) {
        expect(
          localeListResolution([user], withNo),
          const Locale('no'),
          reason: '$user',
        );
      }
      // App 沒提供挪威文時照常落到英文。
      expect(
        localeListResolution(const [Locale('nb', 'NO')], supported),
        const Locale('en'),
      );
    });

    test('[yue-HK, zh-CN] → zh-Hans (yue 不支援，繼續處理 zh-CN)', () {
      final result = localeListResolution([
        const Locale('yue', 'HK'),
        const Locale('zh', 'CN'),
      ], supported);
      expect(
        result,
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
    });

    test('裸 zh (no script no country) → null', () {
      // 沒有 region 資訊無法判定，交給 Flutter 預設（會 fallback 到裸 zh = 繁中）
      expect(localeListResolution([const Locale('zh')], supported), isNull);
    });

    test('空 / null systemLocales → en', () {
      expect(localeListResolution(null, supported), const Locale('en'));
      expect(localeListResolution(const [], supported), const Locale('en'));
    });

    test('完全不支援的語言 [ko-KR] → en', () {
      expect(
        localeListResolution([const Locale('ko', 'KR')], supported),
        const Locale('en'),
      );
    });

    test('支援清單以 af 開頭時，不支援的 [id-ID, hi-IN] → en，不是排第一的 af', () {
      const withAf = [Locale('af'), ...supported];
      expect(
        localeListResolution([
          const Locale('id', 'ID'),
          const Locale('hi', 'IN'),
        ], withAf),
        const Locale('en'),
      );
      expect(
        localeListResolution([const Locale('id')], withAf),
        const Locale('en'),
      );
    });

    test('支援清單沒有 en 時，對不上仍回 null', () {
      expect(
        localeListResolution(const [Locale('ko')], const [Locale('ja')]),
        isNull,
      );
    });
  });

  group('sortedLocaleMetadata', () {
    test('依 nativeName 字典序排列', () {
      final input = <String, LocaleMetadata>{
        'b': const LocaleMetadata(nativeName: 'Banana', translator: ''),
        'a': const LocaleMetadata(nativeName: 'Apple', translator: ''),
        'c': const LocaleMetadata(nativeName: 'Cherry', translator: ''),
      };
      final sorted = sortedLocaleMetadata(input);
      expect(sorted.map((e) => e.value.nativeName), [
        'Apple',
        'Banana',
        'Cherry',
      ]);
    });

    test('空 Map → 空 List', () {
      expect(sortedLocaleMetadata(const {}), isEmpty);
    });
  });

  group('appLocalizationsDelegates', () {
    /// 以 [locale] 建 MaterialApp，回傳解析出的 Material／Cupertino 內建文字。
    Future<(MaterialLocalizations, CupertinoLocalizations)> pumpWith(
      WidgetTester tester,
      Locale locale,
    ) async {
      late MaterialLocalizations material;
      late CupertinoLocalizations cupertino;
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Builder(
            builder: (ctx) {
              material = MaterialLocalizations.of(ctx);
              cupertino = CupertinoLocalizations.of(ctx);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (material, cupertino);
    }

    testWidgets('裸 zh（本 app 的繁中）→ Material／Cupertino 內建文字也是繁中', (tester) async {
      final (material, cupertino) = await pumpWith(tester, const Locale('zh'));
      expect(material.closeButtonTooltip, '關閉');
      expect(cupertino.cutButtonLabel, '剪下');
    });

    testWidgets('zh-Hans → 內建文字維持簡中', (tester) async {
      final (material, cupertino) = await pumpWith(
        tester,
        const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
      );
      expect(material.closeButtonTooltip, '关闭');
      expect(cupertino.cutButtonLabel, '剪切');
    });

    testWidgets('其他語言不受影響（ja）', (tester) async {
      final (material, _) = await pumpWith(tester, const Locale('ja'));
      expect(material.closeButtonTooltip, '閉じる');
    });
  });
}
