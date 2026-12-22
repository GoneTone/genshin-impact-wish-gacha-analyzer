import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:logging/logging.dart';

import 'package:genshin_impact_wish_gacha_analyzer/app_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/log_service.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/team_info.dart';
import 'package:genshin_impact_wish_gacha_analyzer/data/app_repo.dart';
import 'package:genshin_impact_wish_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:genshin_impact_wish_gacha_analyzer/models/accounts_bundle.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/accounts_export.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/accounts_import.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/data_language.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/file_access.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/file_reveal.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/game_dir_locator.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/import_overlap_check.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/importers/uigf_item_resolver.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/log_sanitize.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/platform_import.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/settings_storage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/ads.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/app_release.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/localization_metadata.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/platform.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/review_prompt.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/settings.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/gacha_repository.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_cache_usage.dart';
import 'package:genshin_impact_wish_gacha_analyzer/state/hoyowiki_index.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/layout.dart';
import 'package:genshin_impact_wish_gacha_analyzer/theme/tokens.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/format_bytes.dart';
import 'package:genshin_impact_wish_gacha_analyzer/services/uid_ordering.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/relative_time.dart';
import 'package:genshin_impact_wish_gacha_analyzer/utils/uid_display.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/app_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/banner_link.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/cards/account_management.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/cards/cloud_sync_section.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/cards/log_access_section.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/cards/section_card.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/accounts_picker_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/app_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/confirm_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/current_release_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/export_result_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/import_target_account_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/platform_picker_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/dialogs/share_progress_dialog.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/distribution_legend.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/game_dir_picker.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/page_header.dart';
import 'package:genshin_impact_wish_gacha_analyzer/widgets/translator_text.dart';

/// 設定頁，包含外觀、語言、資料管理、帳號管理、日誌、關於等 section。
class SettingsPage extends ConsumerWidget {
  /// 建立 [SettingsPage]；[pickGameDir] 為 null 時使用系統選資料夾視窗。
  const SettingsPage({super.key, this.pickGameDir});

  /// 選遊戲資料夾的函式，供測試注入。
  final Future<String?> Function()? pickGameDir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final localePref = ref.watch(settingsProvider.select((s) => s.locale));
    final notifier = ref.read(settingsProvider.notifier);

    return SingleChildScrollView(
      padding: EdgeInsets.all(pagePaddingOf(context)),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(title: l.settingsTitle, icon: Icons.settings_outlined),
              SectionCard(
                title: l.settingsAppearance,
                icon: Icons.palette_outlined,
                child: _ThemeRadios(
                  current: themeMode,
                  onChanged: notifier.setThemeMode,
                  l: l,
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsLanguage,
                icon: Icons.language,
                child: _LocaleDropdown(
                  current: localePref,
                  onChanged: notifier.setLocale,
                  l: l,
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsDataLanguage,
                icon: Icons.translate_outlined,
                child: const _DataLanguageSection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsPrivacySectionTitle,
                icon: Icons.shield_outlined,
                child: const _PrivacySection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsAccountManagement,
                icon: Icons.manage_accounts_outlined,
                child: const AccountManagement(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsDataManagement,
                icon: Icons.folder_outlined,
                child: const _DataManagement(),
              ),
              const SizedBox(height: AppSpacing.m),
              // 手機上的遊戲資料夾是固定的，改為顯示讀取遊戲記錄的方式。
              if (ref.watch(isAndroidProvider))
                SectionCard(
                  title: l.settingsLogAccess,
                  icon: Icons.sports_esports_outlined,
                  child: const LogAccessSection(),
                )
              else
                SectionCard(
                  title: l.settingsGameDir,
                  icon: Icons.sports_esports_outlined,
                  child: _GameDirSection(pickDirectory: pickGameDir),
                ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsCloudSync,
                icon: Icons.cloud_sync_outlined,
                child: const CloudSyncSection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsItemData,
                icon: Icons.dataset_outlined,
                child: const _ItemDataSection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsImageCache,
                icon: Icons.image_outlined,
                child: const _ImageCacheSection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsLogs,
                icon: Icons.bug_report_outlined,
                child: const _LogsSection(),
              ),
              const SizedBox(height: AppSpacing.m),
              SectionCard(
                title: l.settingsAbout,
                icon: Icons.info_outline,
                child: const _AboutContent(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 主題模式選擇的 RadioGroup 區塊。
class _ThemeRadios extends StatelessWidget {
  const _ThemeRadios({
    required this.current,
    required this.onChanged,
    required this.l,
  });

  /// 當前選中的主題模式。
  final AppThemeMode current;

  /// 使用者選擇後的回呼。
  final ValueChanged<AppThemeMode> onChanged;

  /// 當前 i18n 字串實例。
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    return RadioGroup<AppThemeMode>(
      groupValue: current,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      child: Column(
        children: [
          for (final entry in {
            AppThemeMode.system: l.settingsThemeSystem,
            AppThemeMode.dark: l.settingsThemeDark,
            AppThemeMode.light: l.settingsThemeLight,
          }.entries)
            RadioListTile<AppThemeMode>(
              title: Text(entry.value),
              value: entry.key,
              contentPadding: EdgeInsets.zero,
            ),
        ],
      ),
    );
  }
}

/// 語系選擇下拉選單，當前語系有翻譯者時附加署名。
class _LocaleDropdown extends ConsumerWidget {
  const _LocaleDropdown({
    required this.current,
    required this.onChanged,
    required this.l,
  });

  /// 當前語系偏好。
  final LanguagePreference current;

  /// 使用者選擇後的回呼。
  final ValueChanged<LanguagePreference> onChanged;

  /// 當前 i18n 字串實例。
  final AppLocalizations l;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metadata = ref.watch(localeMetadataProvider);
    final sorted = sortedLocaleMetadata(metadata);
    final selectableTags = metadata.keys.toSet();
    // 防禦：使用者過去可能存了 supportedLocales 已不存在的代碼（例如
    // 整併前的 "pt-BR"）。若 current 不在當前 dropdown 選項裡，顯示為
    // SystemLanguage 避免 DropdownButtonFormField 因 value 找不到對應
    // 項目而 assert failed。
    final effectiveCurrent =
        current is SystemLanguage ||
            (current is LocaleLanguage &&
                selectableTags.contains((current as LocaleLanguage).code))
        ? current
        : const SystemLanguage();
    final items = [
      DropdownMenuItem<LanguagePreference>(
        value: const SystemLanguage(),
        child: Text(l.settingsLocaleSystem),
      ),
      for (final entry in sorted)
        DropdownMenuItem<LanguagePreference>(
          value: LocaleLanguage(entry.key),
          child: Text(entry.value.nativeName),
        ),
    ];
    final dropdown = DropdownButtonFormField<LanguagePreference>(
      initialValue: effectiveCurrent,
      isExpanded: true,
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      items: items,
      selectedItemBuilder: _onlySelectedLabel(items, effectiveCurrent),
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );

    final translator = l.localeTranslator;
    if (translator.isEmpty) return dropdown;

    final theme = Theme.of(context);
    final creditStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.gacha.textSecondary,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        dropdown,
        const SizedBox(height: AppSpacing.xs),
        TranslatorText(
          raw: l.localeTranslatorLabel(translator),
          style: creditStyle,
        ),
      ],
    );
  }
}

/// 下拉選單按鈕上的已選項目：只有值等於 [selected] 的那項放文字，其餘留空。
///
/// `DropdownButton` 會把每個選項放進 `IndexedStack` 全部排版；選項是各國文字時，每次打開設定頁都要排版全部名稱，
/// 第一次還要載入多種字型（ROG Phone 實測約 51 ms）。展開後的清單仍由 `items` 顯示全部名稱。
DropdownButtonBuilder _onlySelectedLabel<T>(
  List<DropdownMenuItem<T>> items,
  T selected,
) =>
    (context) => [
      for (final item in items)
        item.value == selected ? item.child : const SizedBox.shrink(),
    ];

/// 關於區塊，顯示版本號、更新檢查按鈕與開發團隊資訊。
class _AboutContent extends ConsumerWidget {
  const _AboutContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final version = ref.watch(appVersionProvider);

    ref.listen<ReleaseCheckState>(appReleaseProvider, (prev, next) {
      if (next is ReleaseUpToDate) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l.updateAlreadyLatest)));
      } else if (next is ReleaseCheckFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l.updateCheckFailed(_resolveReason(l, next.reason))),
          ),
        );
      }
    });

    final releaseState = ref.watch(appReleaseProvider);
    final checking = releaseState is ReleaseChecking;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 寬視窗：版本在左、按鈕靠右；窄到放不下時按鈕整組換行。
        // Wrap 預設縮到內容寬，要撐滿整列 spaceBetween 才會把按鈕推到右側。
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.s,
            runSpacing: AppSpacing.s,
            children: [
              Text(l.settingsAboutVersion(version)),
              Wrap(
                spacing: AppSpacing.s,
                runSpacing: AppSpacing.s,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => CurrentReleaseDialog(version: version),
                    ),
                    icon: const Icon(Icons.description_outlined, size: 18),
                    label: Text(l.aboutViewReleaseNotes),
                  ),
                  OutlinedButton.icon(
                    onPressed: checking
                        ? null
                        : () => ref
                              .read(appReleaseProvider.notifier)
                              .check(manual: true),
                    icon: checking
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh, size: 18),
                    label: Text(
                      checking ? l.updateChecking : l.updateCheckButton,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (ref.watch(isAndroidProvider)) ...[
          const SizedBox(height: AppSpacing.s),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const ValueKey('settings.rateOnPlayButton'),
              onPressed: () =>
                  ref.read(reviewPromptProvider).openStoreListing(),
              icon: const Icon(Icons.star_outline, size: 18),
              label: Text(l.aboutRateOnPlay),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        // 固定的英文署名，由右往左的語言下也維持「Developed by GoneTone」的語序。
        Wrap(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.code, size: 16, color: theme.gacha.textSecondary),
            const SizedBox(width: AppSpacing.xs),
            const Text('Developed by '),
            const AppLink(
              url: 'https://github.com/GoneTone',
              child: Text('GoneTone'),
            ),
            const Text(' ('),
            const AppLink(url: TeamInfo.websiteUrl, child: Text(TeamInfo.name)),
            const Text(')'),
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        Wrap(
          spacing: AppSpacing.l,
          runSpacing: AppSpacing.l,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: const [
            BannerLink(
              assetPath: 'assets/banners/gonetone_banner.png',
              url: 'https://blog.reh.tw/',
              semanticLabel: '旋風之音 GoneTone',
              height: 64,
            ),
            BannerLink(
              assetPath: TeamInfo.bannerAsset,
              url: TeamInfo.websiteUrl,
              semanticLabel: TeamInfo.name,
              height: 64,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        const Divider(height: 1),
        const SizedBox(height: AppSpacing.l),
        OutlinedButton.icon(
          key: const ValueKey('settings.gameVersionsButton'),
          onPressed: () => context.go('/games'),
          icon: const Icon(Icons.swap_horiz, size: 18),
          label: Text(l.gameVersionsTitle),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          l.gameVersionsSettingsHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.gacha.textMuted,
          ),
        ),
      ],
    );
  }

  /// 把 notifier 給的 token 轉成 i18n 字串。
  /// Token 格式：
  ///   - "network" / "timeout" / "rateLimited" / "format" / "play"
  ///   - "server:&lt;status&gt;"（status 為 HTTP code）
  String _resolveReason(AppLocalizations l, String token) {
    if (token == 'network') return l.updateErrorNetwork;
    if (token == 'timeout') return l.updateErrorTimeout;
    if (token == 'rateLimited') return l.updateErrorRateLimited;
    if (token == 'format') return l.updateErrorFormat;
    if (token == 'play') return l.updateErrorPlay;
    if (token.startsWith('server:')) {
      final status = token.substring('server:'.length);
      return l.updateErrorServer(status);
    }
    return token;
  }
}

/// 以手動設定 [manual] 為起點解析實際使用的遊戲資料夾（設定失效時退回自動偵測）。
final _gameDirLocationProvider = FutureProvider.autoDispose
    .family<GameDirLocation?, String?>(
      (ref, manual) =>
          ref.read(gameDirLocatorProvider).locate(settingDir: manual),
    );

/// 遊戲資料夾區塊：顯示目前使用的資料夾來源與路徑，並可手動選擇或清除。
class _GameDirSection extends ConsumerWidget {
  /// 建立 [_GameDirSection]；[pickDirectory] 為 null 時使用系統選資料夾視窗。
  const _GameDirSection({this.pickDirectory});

  /// 選資料夾的函式，供測試注入。
  final Future<String?> Function()? pickDirectory;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final manual = ref.watch(settingsProvider.select((s) => s.gameDir));
    final location = ref.watch(_gameDirLocationProvider(manual));
    final text = location.isLoading
        ? ''
        : switch (location.value) {
            null => l.settingsGameDirNone,
            final loc when loc.source == GameDirSource.setting =>
              l.settingsGameDirManual(loc.path),
            final loc => l.settingsGameDirAuto(loc.path),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, maxLines: 3, overflow: TextOverflow.ellipsis),
        const SizedBox(height: AppSpacing.s),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('settings.gameDirChoose'),
              onPressed: () => _choose(context, ref),
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: Text(l.actionChooseGameDir),
            ),
            if (manual != null)
              OutlinedButton.icon(
                key: const ValueKey('settings.gameDirClear'),
                onPressed: () =>
                    ref.read(settingsProvider.notifier).setGameDir(null),
                icon: const Icon(Icons.clear, size: 18),
                label: Text(l.actionClearGameDir),
              ),
          ],
        ),
      ],
    );
  }

  /// 開啟選資料夾流程，選到無效資料夾時以 SnackBar 提示。
  Future<void> _choose(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final outcome = await pickAndSaveGameDir(ref, pickDirectory: pickDirectory);
    if (outcome == GameDirPickOutcome.invalid && ctx.mounted) {
      ScaffoldMessenger.of(
        ctx,
      ).showSnackBar(SnackBar(content: Text(l.gameDirInvalid)));
    }
  }
}

/// 資料管理區塊，提供匯出、匯入、清除當前帳號、清除全部帳號等操作。
class _DataManagement extends ConsumerWidget {
  const _DataManagement();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final hasData = ref.watch(
      gachaRepositoryProvider.select((s) => s.byUid.isNotEmpty),
    );
    final activeUid = ref.watch(
      gachaRepositoryProvider.select((s) => s.activeUid),
    );
    final progress = ref.watch(
      gachaRepositoryProvider.select((s) => s.progress),
    );

    return Wrap(
      spacing: AppSpacing.s,
      runSpacing: AppSpacing.s,
      children: [
        OutlinedButton.icon(
          onPressed: (!hasData || progress != null)
              ? null
              : () => _export(context, ref),
          icon: const Icon(Icons.download_outlined, size: 18),
          label: Text(l.settingsExportData),
        ),
        OutlinedButton.icon(
          onPressed: progress != null ? null : () => _import(context, ref),
          icon: const Icon(Icons.upload_outlined, size: 18),
          label: Text(l.settingsImportData),
        ),
        OutlinedButton.icon(
          onPressed: progress != null
              ? null
              : () => _importFromPlatform(context, ref),
          icon: const Icon(Icons.cloud_sync_outlined, size: 18),
          label: Text(l.settingsImportOtherPlatform),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).gacha.stateDanger,
            foregroundColor: Colors.white,
          ),
          onPressed: (activeUid == null || progress != null)
              ? null
              : () => _clearActive(context, ref, activeUid),
          icon: const Icon(Icons.delete_outline, size: 18),
          label: Text(l.settingsClearActive),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).gacha.stateDanger,
            foregroundColor: Colors.white,
          ),
          onPressed: (!hasData || progress != null)
              ? null
              : () => _clearAll(context, ref),
          icon: const Icon(Icons.delete_forever_outlined, size: 18),
          label: Text(l.settingsClearAll),
        ),
      ],
    );
  }

  /// 匯出帳號資料：把勾選的帳號存成 JSON 檔（Android 也可改為分享）。
  Future<void> _export(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final gacha = ref.read(gachaRepositoryProvider);
    final settings = ref.read(settingsProvider);
    final appVersion = ref.read(appVersionProvider);

    final entries = _localAccountEntries(ref);
    final android = ref.read(isAndroidProvider);
    final picked = await showAccountsPickerDialog(
      context: ctx,
      title: l.settingsExportSelectTitle,
      confirmLabel: android ? l.actionSave : l.confirmExport,
      secondaryConfirmLabel: android ? l.actionShare : null,
      entries: entries,
    );
    if (picked == null || picked.uids.isEmpty) return;
    if (!ctx.mounted) return;

    final now = DateTime.now();
    final fileName = 'genshin_gacha_backup_${fileTimestamp(now)}.json';

    final pickedSet = picked.uids.toSet();
    final filteredByUid = {
      for (final e in gacha.byUid.entries)
        if (pickedSet.contains(e.key)) e.key: e.value,
    };
    final filteredAliases = {
      for (final e in settings.uidAliases.entries)
        if (pickedSet.contains(e.key)) e.key: e.value,
    };
    final filteredOrder = settings.uidOrder
        .where(pickedSet.contains)
        .toList(growable: false);
    final lastActive = pickedSet.contains(settings.lastActiveUid)
        ? settings.lastActiveUid
        : null;

    final Uint8List bytes;
    try {
      bytes = await exportAccountsBytesInBackground(
        byUid: filteredByUid,
        recordsFileOf: ref.read(gachaStorageProvider).recordsFile,
        uidOrder: filteredOrder,
        uidAliases: filteredAliases,
        // 只會輸出 byUid 裡的帳號，不必另外過濾。
        uidAliasUpdatedAt: settings.uidAliasUpdatedAt,
        lastActiveUid: lastActive,
        appVersion: appVersion,
        now: now,
      );
    } catch (e, st) {
      Logger('accounts.io').warning('export failed: building file', e, st);
      if (!ctx.mounted) return;
      await showExportResultDialog(
        ctx,
        success: false,
        message: l.settingsExportFailed(l.importReasonUnreadable),
      );
      return;
    }
    if (!ctx.mounted) return;
    final records = filteredByUid.values.fold<int>(
      0,
      (a, b) => a + b.allRecords.length,
    );

    if (picked.secondary) {
      Logger('accounts.io').info(
        'export share: uids=${pickedSet.length} records=$records '
        'bytes=${bytes.length}',
      );
      await _shareOrReport(
        ctx,
        bytes: bytes,
        fileName: fileName,
        mimeType: 'application/json',
      );
      return;
    }

    final SavedFile? saved;
    try {
      saved = await saveBytes(
        bytes,
        suggestedName: fileName,
        extension: 'json',
        mimeType: 'application/json',
        dialogTitle: l.dialogSaveAsTitle,
      );
    } catch (e, st) {
      Logger('accounts.io').severe('export failed name=$fileName', e, st);
      if (!ctx.mounted) return;
      await showExportResultDialog(
        ctx,
        success: false,
        message: l.settingsExportFailed(l.exportReasonWriteFailed),
      );
      return;
    }
    if (saved == null) return;
    Logger('accounts.io').info(
      'export: uids=${pickedSet.length} records=$records '
      '${_savedLocation(saved)}',
    );
    if (!ctx.mounted) return;
    await showExportResultDialog(
      ctx,
      success: true,
      message: l.settingsExportSuccess(saved.path ?? saved.displayName),
      revealPath: saved.path,
    );
  }

  /// 依帳號排序列出本機所有帳號（別名取自設定），給帳號挑選類對話框用。
  List<AccountPickerEntry> _localAccountEntries(WidgetRef ref) {
    final gacha = ref.read(gachaRepositoryProvider);
    final settings = ref.read(settingsProvider);
    final ordered = mergeUidOrder(
      knownUids: gacha.byUid.keys,
      customOrder: settings.uidOrder,
      lastUpdatedOf: (u) => gacha.byUid[u]!.lastUpdated,
    );
    return [
      for (final uid in ordered)
        AccountPickerEntry(
          uid: uid,
          alias: settings.uidAliases[uid],
          lastUpdated: gacha.byUid[uid]!.lastUpdated,
          recordCount: gacha.byUid[uid]!.allRecords.length,
        ),
    ];
  }

  /// 以 snackbar 顯示「匯入失敗：[reason]」。
  void _showImportFailed(BuildContext ctx, String reason) {
    final l = AppLocalizations.of(ctx)!;
    ScaffoldMessenger.of(
      ctx,
    ).showSnackBar(SnackBar(content: Text(l.settingsImportFailed(reason))));
  }

  /// 匯入本軟體的備份：讀取 JSON、解析後交給共用下游 [_runBundleImport]。
  Future<void> _import(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final String? text;
    try {
      text = await pickTextFile(
        extensions: const ['json'],
        dialogTitle: l.dialogOpenTitle,
      );
    } catch (e, st) {
      Logger('accounts.io').warning('import: read file failed', e, st);
      if (!ctx.mounted) return;
      _showImportFailed(ctx, l.importReasonUnreadable);
      return;
    }
    if (text == null) return;

    final AccountsBundle bundle;
    try {
      bundle = await importAccountsInBackground(text);
    } on ForeignBundleException {
      Logger('accounts.io').warning('import failed: foreign bundle');
      if (!ctx.mounted) return;
      _showImportFailed(ctx, l.importReasonForeignApp);
      return;
    } on UnsupportedSchemaVersionException catch (e) {
      Logger(
        'accounts.io',
      ).warning('import failed: unsupported schema version ${e.version}');
      if (!ctx.mounted) return;
      _showImportFailed(ctx, l.importReasonUnsupportedVersion);
      return;
    } on FormatException catch (e) {
      Logger('accounts.io').warning('import failed: ${e.message}');
      if (!ctx.mounted) return;
      _showImportFailed(ctx, l.importReasonInvalidFormat);
      return;
    }

    if (!ctx.mounted) return;
    await _runBundleImport(ctx, ref, bundle);
  }

  /// 拿到（已解析的）[bundle] 後的共用匯入下游：帳號挑選 → 確認 → 寫入＋補圖。
  /// 由本軟體備份匯入（[_import]）與第三方平台匯入（[_importFromPlatform]）共用。
  ///
  /// [fromPlatform] 只有第三方匯入為 true：對本機已有的帳號做重疊檢查（設計文件
  /// 〈九〉），有提醒時寫進確認對話框，確認鍵改成「仍要匯入」；確認後把沒有匯出時間
  /// 的帳號「最後更新」設為按下匯入的時刻（[stampLastUpdated]）。
  Future<void> _runBundleImport(
    BuildContext ctx,
    WidgetRef ref,
    AccountsBundle bundle, {
    bool fromPlatform = false,
  }) async {
    final l = AppLocalizations.of(ctx)!;

    // Picker：列出檔案內的帳號讓使用者勾選。
    final existing = ref.read(gachaRepositoryProvider).byUid.keys.toSet();
    final entries = [
      for (final a in bundle.accounts)
        AccountPickerEntry(
          uid: a.data.uid,
          alias: a.alias,
          lastUpdated: a.data.lastUpdated,
          recordCount: a.data.allRecords.length,
          badge: existing.contains(a.data.uid)
              ? l.settingsImportMergeBadge
              : null,
        ),
    ];
    if (!ctx.mounted) return;
    final picked = await showAccountsPickerDialog(
      context: ctx,
      title: l.settingsImportSelectTitle,
      confirmLabel: l.confirmContinue,
      entries: entries,
    );
    if (picked == null || picked.uids.isEmpty) return;
    if (!ctx.mounted) return;

    final pickedSet = picked.uids.toSet();
    final filteredBundle = AccountsBundle(
      exportedAt: bundle.exportedAt,
      appVersion: bundle.appVersion,
      lastActiveUid: pickedSet.contains(bundle.lastActiveUid)
          ? bundle.lastActiveUid
          : null,
      accounts: bundle.accounts
          .where((a) => pickedSet.contains(a.data.uid))
          .toList(growable: false),
    );

    // Confirm dialog：以 filteredBundle 重新計算 incoming / conflicts / preserved。
    final incoming = filteredBundle.accounts
        .map((a) => a.data.uid)
        .toList(growable: false);
    final conflicts = incoming.where(existing.contains).toList(growable: false);
    final preserved = (existing.toSet()..removeAll(incoming)).toList()..sort();

    var totalRecords = 0;
    for (final a in filteredBundle.accounts) {
      for (final list in a.data.banners.values) {
        totalRecords += list.length;
      }
    }

    final mask = ref.read(settingsProvider).maskUidInUi;
    final buf = StringBuffer()
      ..writeln(l.settingsImportConfirmIntro(incoming.length, totalRecords));
    for (final a in filteredBundle.accounts) {
      final alias = a.alias;
      final uid = displayUid(a.data.uid, mask: mask);
      buf.writeln(
        alias == null || alias.isEmpty ? '  • $uid' : '  • $uid ($alias)',
      );
    }
    buf.writeln();
    if (conflicts.isEmpty) {
      buf.writeln(l.settingsImportConfirmNoConflict);
    } else {
      buf.writeln(l.settingsImportConfirmMergeHeader);
      for (final uid in conflicts) {
        buf.writeln('  • ${displayUid(uid, mask: mask)}');
      }
    }
    if (preserved.isNotEmpty) {
      buf.writeln();
      buf.writeln(
        l.settingsImportConfirmPreserveFooter(
          preserved.map((u) => displayUid(u, mask: mask)).join(', '),
        ),
      );
    }

    final warning = fromPlatform
        ? _overlapWarning(l, ref, filteredBundle)
        : null;
    final ok = await showConfirmDialog(
      context: ctx,
      title: l.settingsImportConfirmTitle,
      body: buf.toString(),
      cancelLabel: l.actionCancel,
      confirmLabel: warning == null ? l.confirmImport : l.confirmImportAnyway,
      confirmIcon: Icons.check,
      warning: warning,
    );
    if (ok != true) return;
    if (!ctx.mounted) return;

    // fire-and-forget：progress dialog 由 app_shell 既有 ref.listen 自動接管。
    unawaited(
      ref
          .read(gachaRepositoryProvider.notifier)
          .importAccountsAndFetchHoYoWiki(
            fromPlatform
                ? stampLastUpdated(filteredBundle, DateTime.now().toUtc())
                : filteredBundle,
          ),
    );
  }

  /// 對 [bundle] 中本機已有的帳號做重疊檢查，回傳每個對不上的帳號一段的提醒文字；
  /// 都沒問題回 null。
  String? _overlapWarning(
    AppLocalizations l,
    WidgetRef ref,
    AccountsBundle bundle,
  ) {
    final local = ref.read(gachaRepositoryProvider).byUid;
    final mask = ref.read(settingsProvider).maskUidInUi;
    // 記錄時間是牆鐘時間（可能標成 UTC），直接格式化、不轉時區。
    final date = DateFormat('yyyy-MM-dd');
    final warnings = [
      for (final a in bundle.accounts)
        if (local[a.data.uid] case final storage?)
          if (checkImportOverlap(local: storage, incoming: a.data)
              case final m?)
            m.matched == 0
                ? l.importOverlapWarning(
                    displayUid(m.uid, mask: mask),
                    date.format(m.from),
                    date.format(m.to),
                    m.groups,
                  )
                : l.importOverlapWarningPartial(
                    displayUid(m.uid, mask: mask),
                    date.format(m.from),
                    date.format(m.to),
                    m.groups,
                    m.matched,
                  ),
    ];
    return warnings.isEmpty ? null : warnings.join('\n\n');
  }

  /// 從第三方平台匯入：選平台 → 選檔 → 解析（UIGF 需要補資料時顯示進度）→ 匯出檔
  /// 沒有 UID 時選目標帳號 → 共用下游 [_runBundleImport]（含重疊檢查）。
  Future<void> _importFromPlatform(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final log = Logger('wish.import.platform');
    final platform = await showPlatformPickerDialog(context: ctx);
    if (platform == null || !ctx.mounted) return;
    log.info('platform import start platform=${platform.id}');

    final Uint8List? bytes;
    try {
      bytes = await pickFileBytes(
        extensions: platform.fileExtensions,
        dialogTitle: l.dialogOpenTitle,
      );
    } catch (e, st) {
      log.warning(
        'platform import: unable to read file platform=${platform.id}',
        e,
        st,
      );
      if (!ctx.mounted) return;
      _showImportFailed(ctx, l.importReasonUnreadable);
      return;
    }
    if (bytes == null || !ctx.mounted) return;

    final lang = ref.read(dataLanguageProvider);
    final resolver = _ProgressItemResolver(
      UigfItemResolver(
        client: ref.read(httpClientProvider),
        hoyowiki: ref.read(hoyowikiFetcherProvider),
        targetLang: lang != null && isSupportedDataLanguage(lang)
            ? lang
            : 'en-us',
      ),
      open: () => ctx.mounted
          ? showBlockingProgressDialog(ctx, l.importResolvingItems)
          : null,
    );
    AccountsBundle? parsed;
    String? reason;
    try {
      parsed = await platform.parse(bytes, resolver: resolver);
    } on ForeignBundleException catch (e, st) {
      log.warning(
        'platform import: foreign file platform=${platform.id}',
        e,
        st,
      );
      reason = l.importReasonNotPlatformFile(platform.displayName(l));
    } on UigfVersionTooNewException catch (e, st) {
      log.warning('platform import: uigf version too new', e, st);
      reason = l.importReasonUigfVersionTooNew(e.version);
    } on UnknownGachaTypeException catch (e, st) {
      log.warning('platform import: unknown gacha types', e, st);
      reason = l.importReasonUnknownGachaType(e.types.join(', '));
    } on ItemResolveException catch (e, st) {
      log.warning('platform import: item unresolved', e, st);
      reason = l.importReasonItemUnresolved(e.item);
    } catch (e, st) {
      // FormatException 以外的非預期錯誤也要讓使用者看到失敗訊息。
      log.warning('platform import failed platform=${platform.id}', e, st);
      reason = l.importReasonInvalidFormat;
    } finally {
      resolver.close();
    }
    if (!ctx.mounted) return;
    if (parsed == null) {
      _showImportFailed(ctx, reason ?? l.importReasonInvalidFormat);
      return;
    }

    var bundle = parsed;
    if (platform.requiresTargetUid) {
      final uid = await showImportTargetAccountDialog(
        context: ctx,
        platformName: platform.displayName(l),
        accounts: _localAccountEntries(ref),
      );
      if (uid == null || !ctx.mounted) return;
      final existing = ref.read(gachaRepositoryProvider).byUid.containsKey(uid);
      log.info(
        'platform import target uid=${sanitizeUid(uid)} existing=$existing',
      );
      bundle = assignTargetUid(bundle, uid);
    }
    await _runBundleImport(ctx, ref, bundle, fromPlatform: true);
  }

  /// 清除當前 UID [uid] 的所有資料，需使用者輸入 UID 確認。
  Future<void> _clearActive(BuildContext ctx, WidgetRef ref, String uid) async {
    final l = AppLocalizations.of(ctx)!;
    final ok = await showConfirmTypeDialog(
      context: ctx,
      title: l.confirmTitle,
      body: l.confirmClearActiveBody(uid),
      expectedText: uid,
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmDelete,
      confirmIcon: Icons.delete_outline,
    );
    if (ok != true) return;
    await ref.read(gachaRepositoryProvider.notifier).clearActive();
  }

  /// 清除所有帳號資料，需使用者輸入 "DELETE" 確認。
  Future<void> _clearAll(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final ok = await showConfirmTypeDialog(
      context: ctx,
      title: l.confirmTitle,
      body: l.confirmClearAllBody,
      expectedText: 'DELETE',
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmDelete,
      confirmIcon: Icons.delete_outline,
    );
    if (ok != true) return;
    await ref.read(gachaRepositoryProvider.notifier).clearAll();
  }
}

/// 物品資料區塊：提供「更新物品資料」按鈕，非破壞性重抓 HoYoWiki metadata。
class _ItemDataSection extends ConsumerWidget {
  /// 建立 [_ItemDataSection]。
  const _ItemDataSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final hasData = ref.watch(
      gachaRepositoryProvider.select((s) => s.byUid.isNotEmpty),
    );
    final progress = ref.watch(
      gachaRepositoryProvider.select((s) => s.progress),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.settingsRefreshItemDataDesc,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: tokens.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Tooltip(
          message: !hasData ? l.settingsRefreshItemDataEmpty : '',
          child: FilledButton.icon(
            onPressed: (!hasData || progress != null)
                ? null
                : () => _refreshItemData(context, ref),
            icon: const Icon(Icons.sync, size: 18),
            label: Text(l.settingsRefreshItemDataTitle),
          ),
        ),
      ],
    );
  }

  /// 顯示輕量確認 dialog，確認後呼叫 [GachaRepository.refreshAllHoYoWikiMetadata]。
  Future<void> _refreshItemData(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final ok = await showConfirmDialog(
      context: ctx,
      title: l.confirmRefreshItemDataTitle,
      body: l.confirmRefreshItemDataBody,
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmRefreshItemDataConfirm,
      isDanger: false,
    );
    if (ok != true) return;
    // 後端流程獨立於 dialog lifecycle；UpdateProgressDialog 由 app_shell.dart
    // 既有 ref.listen 自動彈出。
    unawaited(
      ref.read(gachaRepositoryProvider.notifier).refreshAllHoYoWikiMetadata(),
    );
  }
}

/// 圖片快取區塊：顯示用量（icon / gallery / 總計），提供「清除詳情圖快取」
/// 與「強制重抓物品圖片」按鈕。
class _ImageCacheSection extends ConsumerStatefulWidget {
  /// 建立 [_ImageCacheSection]。
  const _ImageCacheSection();

  @override
  ConsumerState<_ImageCacheSection> createState() => _ImageCacheSectionState();
}

/// [_ImageCacheSection] 的 state。
class _ImageCacheSectionState extends ConsumerState<_ImageCacheSection> {
  @override
  Widget build(BuildContext context) {
    // 任何進度（更新、匯入、強制重抓）結束時 → cache 容量可能已變動，刷新。
    // 進度從非 null → null（包含 UpdateCompleted 與 clearProgress 取消路徑）
    // 都會落地此 listener。
    ref.listen(gachaRepositoryProvider.select((s) => s.progress), (prev, next) {
      if (prev != null && next == null) {
        ref.invalidate(hoyowikiCacheUsageProvider);
      }
    });

    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final usageAsync = ref.watch(hoyowikiCacheUsageProvider);
    final hasData = ref.watch(
      gachaRepositoryProvider.select((s) => s.byUid.isNotEmpty),
    );
    final progress = ref.watch(
      gachaRepositoryProvider.select((s) => s.progress),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        usageAsync.when(
          loading: () => _UsageRows(
            total: l.settingsImageCacheCalculating,
            icons: l.settingsImageCacheCalculating,
            gallery: l.settingsImageCacheCalculating,
            muted: true,
            theme: theme,
            l: l,
          ),
          error: (e, st) => Text(
            l.settingsImageCacheFailed,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: tokens.stateDanger,
            ),
          ),
          data: (u) => _UsageRows(
            total: formatBytes(u.totalBytes),
            icons: formatBytes(u.iconBytes),
            gallery: formatBytes(u.galleryBytes),
            muted: false,
            theme: theme,
            l: l,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: tokens.stateDanger,
                foregroundColor: Colors.white,
              ),
              onPressed:
                  (progress != null ||
                      usageAsync.when(
                        loading: () => true,
                        error: (e, _) => false,
                        data: (u) => u.galleryBytes <= 0,
                      ))
                  ? null
                  : () => _clearGallery(context),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: Text(l.settingsImageCacheClearGallery),
            ),
            Tooltip(
              message: !hasData ? l.settingsRefetchHoyoWikiImagesEmpty : '',
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.stateDanger,
                  foregroundColor: Colors.white,
                ),
                onPressed: (!hasData || progress != null)
                    ? null
                    : () => _refetchAll(context),
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(l.settingsRefetchHoyoWikiImagesTitle),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 顯示「清除詳情圖快取」確認 dialog，確認後呼叫 `deleteGalleryCacheFiles`。
  Future<void> _clearGallery(BuildContext ctx) async {
    final l = AppLocalizations.of(ctx)!;
    final usage = ref.read(hoyowikiCacheUsageProvider).value;
    final sizeText = usage == null ? '' : formatBytes(usage.galleryBytes);
    final ok = await showConfirmDialog(
      context: ctx,
      title: l.confirmClearGalleryCacheTitle,
      body: l.confirmClearGalleryCacheBody(sizeText),
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmClearGalleryCacheConfirm,
      isDanger: true,
    );
    if (ok != true) return;
    try {
      final storage = ref.read(hoyowikiIndexStorageProvider);
      await storage.deleteGalleryCacheFiles();
      if (!ctx.mounted) return;
      ref.invalidate(hoyowikiCacheUsageProvider);
      Logger('gacha.hoyowiki.storage').info('user cleared gallery cache');
    } catch (e, st) {
      Logger('gacha.hoyowiki.storage').warning('clear gallery failed', e, st);
      if (!ctx.mounted) return;
      ref.invalidate(hoyowikiCacheUsageProvider);
      ScaffoldMessenger.of(
        ctx,
      ).showSnackBar(SnackBar(content: Text(l.settingsImageCacheClearFailed)));
    }
  }

  /// 顯示確認 dialog，確認後呼叫 [GachaRepository.forceRefetchAllHoYoWikiImages]。
  Future<void> _refetchAll(BuildContext ctx) async {
    final l = AppLocalizations.of(ctx)!;
    final ok = await showConfirmDialog(
      context: ctx,
      title: l.confirmRefetchHoyoWikiTitle,
      body: l.confirmRefetchHoyoWikiBody,
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmRefetchHoyoWikiConfirm,
      isDanger: true,
    );
    if (ok != true) return;
    // 後端流程獨立於 dialog lifecycle；UpdateProgressDialog 由 app_shell.dart
    // 既有 ref.listen 自動彈出。
    unawaited(
      ref
          .read(gachaRepositoryProvider.notifier)
          .forceRefetchAllHoYoWikiImages(),
    );
  }
}

/// 「總計 / 小圖示 / 詳情圖」三行用量顯示。
class _UsageRows extends StatelessWidget {
  /// 建立 [_UsageRows]。
  const _UsageRows({
    required this.total,
    required this.icons,
    required this.gallery,
    required this.muted,
    required this.theme,
    required this.l,
  });

  /// 總計顯示文字（格式化後的 bytes 字串或「計算中…」）。
  final String total;

  /// 小圖示 bytes 字串。
  final String icons;

  /// 詳情圖 bytes 字串。
  final String gallery;

  /// 是否套用 textMuted 風格（loading 狀態下）。
  final bool muted;

  /// 當前 ThemeData。
  final ThemeData theme;

  /// 當前 i18n 字串實例。
  final AppLocalizations l;

  @override
  Widget build(BuildContext context) {
    final tokens = theme.gacha;
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: muted ? tokens.textMuted : tokens.textPrimary,
    );
    final secondaryStyle = theme.textTheme.bodyMedium?.copyWith(
      color: muted ? tokens.textMuted : tokens.textSecondary,
    );
    Widget row(String label, String value, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      // 數值放不下時換到下一行並靠右，長語言＋大字級下的「計算中」也不會擠出右緣。
      child: CompactLegendRow(
        name: Text(label, style: style),
        numbers: Text(value, style: style, textAlign: TextAlign.end),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(l.settingsImageCacheTotal, total, labelStyle),
        row(l.settingsImageCacheIcons, icons, secondaryStyle),
        row(l.settingsImageCacheGallery, gallery, secondaryStyle),
      ],
    );
  }
}

/// 存檔位置的 log 片段：桌面為脫敏後的 `path=...`，Android 沒有路徑只有 `name=...`。
String _savedLocation(SavedFile saved) => saved.path != null
    ? 'path=${sanitizeFsPath(saved.path!)}'
    : 'name=${saved.displayName}';

/// 以系統分享面板分享 [bytes]；失敗時跳出「無法分享」結果視窗，成功不提示。
Future<void> _shareOrReport(
  BuildContext ctx, {
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final l = AppLocalizations.of(ctx)!;
  final ok = await shareBytes(bytes, fileName: fileName, mimeType: mimeType);
  if (ok || !ctx.mounted) return;
  await showExportResultDialog(ctx, success: false, message: l.shareFailed);
}

/// 隱私設定區塊：「遮蔽介面 UID」開關、廣告隱私權選項（Android 且需要時）與隱私權政策連結。
class _PrivacySection extends ConsumerWidget {
  /// 建立 [_PrivacySection]。
  const _PrivacySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = theme.gacha;
    final maskUid = ref.watch(settingsProvider.select((s) => s.maskUidInUi));
    final notifier = ref.read(settingsProvider.notifier);

    final maskSwitch = SwitchListTile(
      key: const ValueKey('settings.maskUidInUiSwitch'),
      value: maskUid,
      title: Text(l.settingsMaskUidInUi),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.xs),
        child: Text(
          l.settingsMaskUidInUiHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.textSecondary,
          ),
        ),
      ),
      contentPadding: EdgeInsets.zero,
      onChanged: notifier.setMaskUidInUi,
    );

    final showAdPrivacy =
        ref.watch(isAndroidProvider) &&
        ref.watch(adsProvider.select((s) => s.privacyOptionsRequired));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        maskSwitch,
        if (showAdPrivacy) ...[
          const SizedBox(height: AppSpacing.s),
          Text(
            l.settingsAdPrivacyOptionsHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              key: const ValueKey('settings.adPrivacyOptionsButton'),
              onPressed: () =>
                  ref.read(adsProvider.notifier).showPrivacyOptions(),
              child: Text(l.settingsAdPrivacyOptions),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.s),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            key: const ValueKey('settings.privacyPolicyButton'),
            onPressed: () =>
                openExternalUrl(Uri.parse(AppRepo.privacyPolicyUrl)),
            child: Text(l.settingsPrivacyPolicy),
          ),
        ),
      ],
    );
  }
}

/// 日誌區塊，提供回報問題、匯出日誌、開啟資料夾（Android 為分享日誌）、清除日誌等操作。
class _LogsSection extends ConsumerWidget {
  /// 建立 [_LogsSection]。
  const _LogsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final android = ref.watch(isAndroidProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.settingsLogsHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.gacha.textMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.s,
          children: [
            OutlinedButton.icon(
              onPressed: () => openExternalUrl(Uri.parse(AppRepo.newIssueUrl)),
              icon: const Icon(Icons.bug_report_outlined, size: 18),
              label: Text(l.settingsLogsReport),
            ),
            OutlinedButton.icon(
              onPressed: () => _export(context, ref),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: Text(l.settingsLogsExport),
            ),
            if (android)
              OutlinedButton.icon(
                onPressed: () => _share(context, ref),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(l.settingsLogsShare),
              )
            else
              OutlinedButton.icon(
                onPressed: () => _openFolder(context, ref),
                icon: const Icon(Icons.folder_open_outlined, size: 18),
                label: Text(l.settingsLogsOpenFolder),
              ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: theme.gacha.stateDanger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _clear(context, ref),
              icon: const Icon(Icons.delete_outline, size: 18),
              label: Text(l.settingsLogsClear),
            ),
          ],
        ),
      ],
    );
  }

  /// 組出日誌匯出內容（UTF-8）與建議檔名。
  Future<({Uint8List bytes, String fileName})> _buildBundle(
    WidgetRef ref,
  ) async {
    final bundle = await ref
        .read(logServiceProvider)
        .buildExportBundle(
          appVersion: ref.read(appVersionProvider),
          osDescription:
              '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
          localeTag: Platform.localeName,
          themeMode: ref.read(settingsProvider).themeMode.name,
        );
    return (
      bytes: utf8.encode(bundle),
      fileName: 'giwga_logs_${fileTimestamp(DateTime.now())}.log',
    );
  }

  /// 匯出應用程式日誌至使用者指定位置。
  Future<void> _export(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    // FilePicker.saveFile 要求 bytes 一開始就備妥，所以先組 bundle 再開存檔對話框。
    final ({Uint8List bytes, String fileName}) bundle;
    try {
      bundle = await _buildBundle(ref);
    } catch (e, st) {
      Logger('accounts.io').severe('logs export failed: build bundle', e, st);
      if (!ctx.mounted) return;
      await showExportResultDialog(
        ctx,
        success: false,
        message: l.settingsLogsExportFailed(e.toString()),
      );
      return;
    }
    final (:bytes, :fileName) = bundle;
    final SavedFile? saved;
    try {
      saved = await saveBytes(
        bytes,
        suggestedName: fileName,
        extension: 'log',
        mimeType: 'text/plain',
        dialogTitle: l.dialogSaveAsTitle,
      );
    } catch (e, st) {
      Logger('accounts.io').severe('logs export failed name=$fileName', e, st);
      if (!ctx.mounted) return;
      await showExportResultDialog(
        ctx,
        success: false,
        message: l.settingsLogsExportFailed(e.toString()),
      );
      return;
    }
    if (saved == null) return;
    Logger(
      'accounts.io',
    ).info('logs exported: ${_savedLocation(saved)} bytes=${bytes.length}');
    if (!ctx.mounted) return;
    await showExportResultDialog(
      ctx,
      success: true,
      message: l.settingsLogsExportSuccess(saved.path ?? saved.displayName),
      revealPath: saved.path,
    );
  }

  /// 以系統分享面板分享應用程式日誌（Android）。
  Future<void> _share(BuildContext ctx, WidgetRef ref) async {
    final ({Uint8List bytes, String fileName}) bundle;
    try {
      bundle = await _buildBundle(ref);
    } catch (e, st) {
      Logger('accounts.io').severe('logs share failed: build bundle', e, st);
      if (!ctx.mounted) return;
      await showExportResultDialog(
        ctx,
        success: false,
        message: AppLocalizations.of(ctx)!.shareFailed,
      );
      return;
    }
    final (:bytes, :fileName) = bundle;
    Logger(
      'accounts.io',
    ).info('logs share: name=$fileName bytes=${bytes.length}');
    if (!ctx.mounted) return;
    await _shareOrReport(
      ctx,
      bytes: bytes,
      fileName: fileName,
      mimeType: 'text/plain',
    );
  }

  /// 在檔案總管中開啟日誌資料夾。
  Future<void> _openFolder(BuildContext ctx, WidgetRef ref) async {
    final log = ref.read(logServiceProvider);
    await openFolder(log.logsDir.path);
  }

  /// 清除所有日誌，需使用者輸入 "CLEAR" 確認。
  Future<void> _clear(BuildContext ctx, WidgetRef ref) async {
    final l = AppLocalizations.of(ctx)!;
    final ok = await showConfirmTypeDialog(
      context: ctx,
      title: l.confirmTitle,
      body: l.settingsLogsClearConfirmBody,
      expectedText: 'CLEAR',
      cancelLabel: l.actionCancel,
      confirmLabel: l.confirmDelete,
      confirmIcon: Icons.delete_outline,
    );
    if (ok != true) return;
    if (!ctx.mounted) return;
    await ref.read(logServiceProvider).clearAll();
    Logger('accounts.io').info('logs cleared by user');
  }
}

/// 資料語言區塊：選擇資料語言（獨立於 UI 語言）＋「統一資料語言」按鈕。
class _DataLanguageSection extends ConsumerStatefulWidget {
  /// 建立 [_DataLanguageSection]。
  const _DataLanguageSection();

  @override
  ConsumerState<_DataLanguageSection> createState() =>
      _DataLanguageSectionState();
}

/// [_DataLanguageSection] 的 state。
class _DataLanguageSectionState extends ConsumerState<_DataLanguageSection> {
  /// 統一轉換進行中（禁用下拉與按鈕、顯示進度）。
  bool _busy = false;

  /// 執行「統一資料語言」並以 [AppDialog] 顯示結果或錯誤。
  Future<void> _unify(AppLocalizations l) async {
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(gachaRepositoryProvider.notifier)
          .unifyDataLanguage();
      if (!mounted) return;
      await _showResultDialog(
        context,
        title: l.settingsDataLanguageUnify,
        body: result.allFailed
            ? l.settingsDataLanguageUnifyFailed
            : [
                l.settingsDataLanguageUnifyDone(
                  result.converted,
                  result.unresolved,
                ),
                if (result.failedAccounts > 0)
                  l.settingsDataLanguageUnifyPartialFailed(
                    result.failedAccounts,
                  ),
              ].join('\n'),
      );
    } catch (_) {
      if (!mounted) return;
      await _showResultDialog(
        context,
        title: l.settingsDataLanguageUnify,
        body: l.settingsDataLanguageUnifyFailed,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 以 [AppDialog] 顯示結果／錯誤訊息（含關閉按鈕）。
  Future<void> _showResultDialog(
    BuildContext context, {
    required String title,
    required String body,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        size: AppDialogSize.sm,
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(MaterialLocalizations.of(ctx).okButtonLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final current = ref.watch(dataLanguageProvider);
    final items = [
      DropdownMenuItem<String?>(
        value: null,
        child: Text(l.settingsDataLanguageUnset),
      ),
      for (final o in kDataLanguageOptions)
        DropdownMenuItem<String?>(value: o.code, child: Text(o.label)),
    ];
    final notifier = ref.read(settingsProvider.notifier);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l.settingsDataLanguageDesc,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.gacha.textSecondary,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        DropdownButtonFormField<String?>(
          initialValue: current,
          isExpanded: true,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          items: items,
          selectedItemBuilder: _onlySelectedLabel(items, current),
          onChanged: _busy ? null : (v) => notifier.setDataLanguage(v),
        ),
        const SizedBox(height: AppSpacing.s),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: (current == null || _busy) ? null : () => _unify(l),
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync),
            label: Text(
              _busy
                  ? l.settingsDataLanguageUnifying
                  : l.settingsDataLanguageUnify,
            ),
          ),
        ),
      ],
    );
  }
}

/// 第一次需要補資料時才呼叫 [open]（顯示進度對話框）的 [ItemResolver] 包裝；
/// UIGF 檔欄位齊全時不會呼叫 resolver，也就不會閃出對話框。
class _ProgressItemResolver implements ItemResolver {
  /// 建立 [_ProgressItemResolver]，實際查詢交給 [_inner]。
  _ProgressItemResolver(this._inner, {required this.open});

  /// 實際查詢名稱與星級的 resolver。
  final ItemResolver _inner;

  /// 開啟進度對話框並回傳關閉它的函式；無法開啟時回 null。
  final CloseProgressDialog? Function() open;

  /// 是否已開過進度對話框。
  bool _opened = false;

  /// 關閉進度對話框的函式；尚未開啟時為 null。
  CloseProgressDialog? _close;

  /// 第一次呼叫時開啟進度對話框。
  void _markUsed() {
    if (_opened) return;
    _opened = true;
    _close = open();
  }

  /// 關閉進度對話框（若有開啟）；可重複呼叫。
  void close() => _close?.call();

  @override
  Future<({String name, String lang})> nameFor(String itemId) {
    _markUsed();
    return _inner.nameFor(itemId);
  }

  @override
  Future<int> rankFor(String name, String lang) {
    _markUsed();
    return _inner.rankFor(name, lang);
  }
}
