# 團隊改名：米遊宇宙共研社 MiYouverse Lab

## 目的

團隊從「原神資訊站 Genshin Impact Info」改名為「米遊宇宙共研社 MiYouverse Lab」，網域從 `genshininfo.reh.tw` 改為 `miyouverse.reh.tw`。專案內現役的名稱、網址、Banner 全部換成新的，不限於畫面上看得到的地方。

新網址已實測（2026-12-04）：首頁與 `/archives/97` 回 200；`/facebook`、`/discord`、`/line` 302 到與舊網址相同的社群。

## 範圍

| 位置 | 改動 |
|------|------|
| `lib/data/team_info.dart` | `name` 與 4 個 URL 換新；關於頁「Developed by」、Banner 連結、底部社群列都讀這裡 |
| `assets/banners/` | 刪掉 `genshin_info_banner.png`，新增 `miyouverse_banner.png`（使用者提供的新圖，縮到高 192px，約 513×192，比照舊圖約 3 倍顯示高度）；`lib/pages/settings_page.dart` 改引用新檔名 |
| `scripts/build_installer/installer.iss` | `MyAppPublisher`、`MyAppURL` 換新（`AppCopyright` 跟著 `MyAppPublisher` 走）；`AppId` 不動，舊版可直接升級 |
| `README.md`／`README_EN.md`／`README_JA-JP.md`／`README_ZH-HANS.md` | 社群介紹文那行的站名與網址；簡體版比照現有做法寫成「米游宇宙共研社」 |
| `.claude/skills/writing-release-notes/SKILL.md` | 範例與規則裡的站名、網址換新 |
| `test/utils/github_release_linkify_test.dart` | 測試輸入的網址換新 |

## 不做

- `docs/superpowers/` 既有的 spec 與 plan：當時的紀錄，維持原樣（使用者決定）。
- 截圖（`docs/images/`）：Windows 截圖右下角有舊名稱，不重拍（使用者決定）。
- 鳴潮專案的 release-notes skill 範本：暫不處理（使用者決定）。

## 方案

只有一種合理做法：直接換掉常數與資產。名稱與網址已集中在 `TeamInfo`，App 內所有顯示點都讀它，不需要新的抽象；其餘是文件與安裝程式的字串替換。

## 版面

新 Banner 在 64dp 高時寬約 171dp（舊圖約 121dp）。電腦版與 GoneTone Banner（約 305dp）仍並排於同一行；手機直向本來就由 `Wrap` 換行，不會溢出。新團隊名稱長度與舊名稱相近，底部社群列的既有版面測試以 `TeamInfo.name` 斷言，可直接涵蓋。

## 驗收

- `fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test` 全綠。
- `git grep -i -E "genshininfo|原神資訊站|原神资讯站|Genshin Impact Info|genshin_info"` 除 `docs/superpowers/` 外無結果。
- 實際開 Windows 版看關於頁 Banner 與底部社群列；Android 模擬器（直向、橫向）看關於頁 Banner 與側欄社群列。
