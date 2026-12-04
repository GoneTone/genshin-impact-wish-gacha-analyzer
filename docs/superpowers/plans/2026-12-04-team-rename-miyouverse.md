# 團隊改名：米遊宇宙共研社 MiYouverse Lab Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把專案內現役的團隊名稱、網址、關於頁 Banner 從「原神資訊站 Genshin Impact Info」／`genshininfo.reh.tw` 換成「米遊宇宙共研社 MiYouverse Lab」／`miyouverse.reh.tw`。

**Architecture:** App 內名稱與網址集中在 `TeamInfo` 常數，改一處全 App 生效；Banner 換資產檔並改引用路徑；安裝程式、README、skill 為字串替換。

**Tech Stack:** Flutter（FVM）、Inno Setup、Python + Pillow（只用來縮圖）。

**Spec:** `docs/superpowers/specs/2026-12-04-team-rename-miyouverse-design.md`

## Global Constraints

- 新名稱：`米遊宇宙共研社 MiYouverse Lab`；簡體 README 用 `米游宇宙共研社`。
- 新網址：`https://miyouverse.reh.tw/`、`/facebook`、`/discord`、`/line`、`/archives/97`（路徑與舊網址相同，只換網域）。
- `docs/superpowers/` 既有檔案、`docs/images/` 截圖、鳴潮 repo 一律不動。
- 分支：`chore/rename-team-miyouverse`（已建立）；commit 用 PowerShell（GPG 簽章），英文 conventional commits，結尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- `installer.iss` 本機為 CRLF，編輯後保持原換行與編碼。
- 提交前：`fvm dart format lib/ test/`、`fvm flutter analyze`（No issues found!）、`fvm flutter test`（All tests passed!）。

## Review Focus

1. 漏改：全文搜尋舊名稱／網域／舊檔名，除 `docs/superpowers/` 外必須為零（Task 3 Step 2）。
2. 新 Banner 在電腦版與 GoneTone Banner 並排、手機直向換行，不溢出（Task 4 實跑）。
3. 新圖縮圖後保留透明背景（RGBA），在深色主題上不出現白底（Task 2 Step 1 斷言 mode）。
4. 底部社群列換新名稱後不溢出：既有 `test/pages/app_shell_test.dart`、`test/widgets/team_links_bar_test.dart` 以 `TeamInfo.name` 斷言版面，全套測試即涵蓋。
5. Windows 舊版升級：`AppId` 不得變動（Task 3 只改 `MyAppPublisher`／`MyAppURL`）。

---

### Task 1: TeamInfo 名稱與網址

**Files:**
- Modify: `lib/data/team_info.dart:10-22`
- Modify: `test/data/team_info_test.dart`
- Modify: `test/utils/github_release_linkify_test.dart:62-63`

**Interfaces:**
- Produces: `TeamInfo.name`、`TeamInfo.websiteUrl`（Task 2 的 Banner 沿用，不改名）。

- [ ] **Step 1: 在 `test/data/team_info_test.dart` 的 group 內加測試，鎖住新值**

```dart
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
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `fvm flutter test test/data/team_info_test.dart`
Expected: FAIL（name 仍為舊值）

- [ ] **Step 3: 改 `lib/data/team_info.dart`**：`name = '米遊宇宙共研社 MiYouverse Lab'`，4 個 URL 的網域 `genshininfo.reh.tw` → `miyouverse.reh.tw`（路徑不變）。

- [ ] **Step 4: 把 `github_release_linkify_test.dart` 第 62–63 行兩處 `https://genshininfo.reh.tw/archives/97` 換成 `https://miyouverse.reh.tw/archives/97`**

- [ ] **Step 5: 跑測試確認通過**

Run: `fvm flutter test test/data/team_info_test.dart test/utils/github_release_linkify_test.dart test/widgets/team_links_bar_test.dart test/pages/app_shell_test.dart`
Expected: All tests passed!

- [ ] **Step 6: Commit**

```powershell
git add lib/data/team_info.dart test/data/team_info_test.dart test/utils/github_release_linkify_test.dart
git commit -m "feat(team): rename team to MiYouverse Lab and move to miyouverse.reh.tw"
```

### Task 2: 關於頁 Banner 換新圖

**Files:**
- Create: `assets/banners/miyouverse_banner.png`
- Delete: `assets/banners/genshin_info_banner.png`
- Modify: `lib/pages/settings_page.dart:421`

- [ ] **Step 1: 縮圖並存成新資產**

來源：`C:\Users\p2902\.t3\userdata\attachments\200a221e-bc01-49f5-a4f3-bf28d16840da-2509d31c-5d16-4995-86b9-5cff117883fc.png`（1020×382 RGBA）。用 Pillow 以 LANCZOS 等比縮到高 192（寬 `round(1020*192/382)` = 513），存為 `assets/banners/miyouverse_banner.png`（`optimize=True`）。
驗證：重新開檔斷言 `size == (513, 192)` 且 `mode == 'RGBA'`。

- [ ] **Step 2: `git rm assets/banners/genshin_info_banner.png`**（`pubspec.yaml` 列的是整個 `assets/banners/` 目錄，不需改）

- [ ] **Step 3: `settings_page.dart:421` 的 `assetPath` 改成 `'assets/banners/miyouverse_banner.png'`**

- [ ] **Step 4: 驗證**

Run: `fvm flutter analyze` → `No issues found!`；`fvm flutter test test/pages/` → All tests passed!

- [ ] **Step 5: Commit**

```powershell
git add assets/banners/ lib/pages/settings_page.dart
git commit -m "feat(settings): replace team banner with MiYouverse Lab artwork"
```

### Task 3: 安裝程式、README、skill 文字

**Files:**
- Modify: `scripts/build_installer/installer.iss:13-14`
- Modify: `README.md:22`、`README_EN.md:22`、`README_JA-JP.md:22`、`README_ZH-HANS.md:22`
- Modify: `.claude/skills/writing-release-notes/SKILL.md:81,95,106,126`

- [ ] **Step 1: 逐檔替換**

| 檔案 | 改成 |
|------|------|
| `installer.iss:13` | `#define MyAppPublisher "米遊宇宙共研社 MiYouverse Lab"` |
| `installer.iss:14` | `#define MyAppURL      "https://miyouverse.reh.tw/"` |
| `README.md:22` | `- 米遊宇宙共研社：<https://miyouverse.reh.tw/archives/97>` |
| `README_EN.md:22` | `- 米遊宇宙共研社 (MiYouverse Lab): <https://miyouverse.reh.tw/archives/97>` |
| `README_JA-JP.md:22` | `- 米遊宇宙共研社 (MiYouverse Lab)：<https://miyouverse.reh.tw/archives/97>` |
| `README_ZH-HANS.md:22` | `- 米游宇宙共研社：<https://miyouverse.reh.tw/archives/97>` |
| `SKILL.md` 81、95 行 | `原神資訊站 Genshin Impact Info (https://genshininfo.reh.tw/archives/97)` → `米遊宇宙共研社 MiYouverse Lab (https://miyouverse.reh.tw/archives/97)` |
| `SKILL.md` 106、126 行 | 「原神資訊站 Genshin Impact Info」→「米遊宇宙共研社 MiYouverse Lab」；反例「英文版只留 "Genshin Info Site"」改成「英文版只留 "MiYouverse Lab"（拿掉中文名）」 |

README 的全形冒號、括號照原行保留，只換名稱與網址。

- [ ] **Step 2: 全文搜尋確認無殘留**

Run: `git grep -n -i -E "genshininfo|原神資訊站|原神资讯站|Genshin Impact Info|Genshin Info Site|genshin_info" -- . ':!docs/superpowers'`
Expected: 無輸出

- [ ] **Step 3: 確認 `installer.iss` 仍為 CRLF**：`file scripts/build_installer/installer.iss` 含 `CRLF`（或 `git diff` 只顯示兩行變更）。

- [ ] **Step 4: Commit**

```powershell
git add scripts/build_installer/installer.iss README.md README_EN.md README_JA-JP.md README_ZH-HANS.md .claude/skills/writing-release-notes/SKILL.md
git commit -m "docs: rename team to MiYouverse Lab in installer, READMEs and release-notes skill"
```

### Task 4: 整體驗證

- [ ] **Step 1:** `fvm dart format lib/ test/`（無變更）、`fvm flutter analyze` → `No issues found!`、`fvm flutter test` → `All tests passed!`
- [ ] **Step 2:** `fvm flutter run -d windows`，看設定頁「關於」：新 Banner 與 GoneTone 並排、點擊開 `https://miyouverse.reh.tw/`；底部社群列顯示新名稱不溢出；把視窗拉窄確認 Banner 換行。
- [ ] **Step 3:** Android 模擬器（不碰實機）直向與橫向各看一次關於頁 Banner 與側欄社群列；先按掉 AdMob validator 浮層。
- [ ] **Step 4:** 開 PR（標題英文，描述繁中），描述註明：截圖、`docs/superpowers` 舊文件、鳴潮 skill 依使用者決定不改。
