---
name: writing-release-notes
description: Use when drafting GitHub release notes or changelog content for this project (Genshin Impact Wish Gacha Analyzer). Triggers when the user asks to write release content for a new version, summarize a tag-to-tag diff (e.g. "v1.0.0...v1.1.0"), or produce "更新內容 / 版本說明 / release note". Produces bilingual (en on top, zh-Hant on bottom) Discord-style prose for headline features with a short bullet list for minor items — NOT a corporate-style changelog with one section header per category. Also appends a separate short plain-text Google Play "What's new" (en-US + zh-TW, max 500 characters each).
---

# Writing Release Notes (this project)

**使用者校稿過的偏好（2026-11-26，鳴潮姐妹專案 v1.10.0 校稿時提出，兩邊同步）**：
- **先讀 PR 描述再寫**：只看 commit 標題會漏掉真正修了什麼問題、在什麼情境發生。範圍內每個 PR 都要用 `gh pr view` 讀過描述。
- **只影響單一平台的要標明**：hero 散文點出平台（「在 Android 上⋯」），bullet 開頭寫「Android：」／「Windows：」或句尾加「（Windows）」。兩個平台共用的程式不標；問題只在某平台測出、但程式是共用的，也不標。
- **bug fix 要寫成「修正了⋯的問題」**：不要寫成「這版起不會再⋯」，讀起來像原本就故意這樣設計。
- **另外附上 Google Play 版更新內容**：見下方「Google Play 更新內容」。

**使用者校稿過的偏好（2026-12-06，鳴潮 v1.11.0／原神 v1.9.0，兩邊同步）**：
- **GitHub 版的 bullet 區最後也放一句幽默的話**：和 Google Play 版最後一條用同一句（例如抽卡運氣），emoji 只放在這一條，中英文都要有。
- **英文在前**：GitHub 版 `## What's New` 在上、`## 此版本重點` 在下；Google Play 版也是英文 code block 在前。寫稿仍先寫繁中、再重寫英文，只有輸出順序反過來。

## 風格摘要

**雙語輸出**：英文在上、繁體中文在下，內容對齊（同樣的 hero 段落數、同樣的 bullet 數、同樣的 emoji 位置）。兩個 H2 直接相鄰，**不加 `---` 水平線**。

每一語言內部：單一 `## What's New` / `## 此版本重點` 標題開場，前段用 1–3 段**散文**敘述主打功能，最後接一段「On top of that, we also did:」/「除此之外，我們還做了：」+ 條列次要項。整體語氣像 Discord 公告，不是 SaaS changelog。

## 為什麼這樣寫

- **重點功能用散文**：可以一邊介紹一邊埋槽點、把使用情境帶出來，讀者比較記得住
- **次要項用 bullet**：本來就不需要鋪陳，硬寫散文反而拖
- **不切 H2/H3 per feature**：分節會讓 release note 看起來像產品手冊，喪失「聊天感」

## 結構（必照）

整份輸出順序（兩個 H2 直接相鄰，**不加 `---`**）：

```
## What's New
（英文 hero 散文）
（英文 bullet 區）

## 此版本重點
（繁中 hero 散文）
（繁中 bullet 區）
```

每一語言內部：

1. **ONE H2**：英文用 `## What's New`、繁中用 `## 此版本重點`（不要再切子標題；散文段落自帶轉場）
2. **Hero 散文**（1–3 段，每段一個主題群）
   - 開頭 hook：rhetorical 問題、callback 舊體驗、痛點吐槽——讓讀者一秒進入情境
   - 一段內可以串多個相關功能（例：隱私 UID 遮罩 + 移除使用者資料 → 同段「隱私 / 資料清理」）
   - 第二人稱直接對讀者：英文 "your / click / no more"；繁中「你的 / 點下去 / 終於不用」
   - emoji 偶爾用，每段 1–2 個，挑自然停頓處（句末或破折號前後）；**中英文 emoji 位置要對齊**
3. **過場句 + bullet 區**
   - 英文過場："On top of that, we also did:"
   - 繁中過場：「除此之外，我們還做了：」
   - 每條：`Topic: detail (with a cheeky aside if it fits)` / `主題：細節（可加調皮註解）`
   - **最後一條固定放一句幽默的話**（和 Google Play 版最後一條同一句），emoji 只放在這一條
   - **中英文 bullet 條數與順序要一一對應**

## 取得素材

```bash
git log <prev-tag>..HEAD --oneline                                    # 看所有 commit
git log <prev-tag>..HEAD --merges --pretty=format:"%h %s"             # PR 標題（高層脈絡）
gh pr view <n> --json title,body                                   # 每個 PR 的描述（必讀）
git diff <prev-tag>..HEAD -- README.md README_ZH-HANT.md              # 確認對外講法
git diff <prev-tag>..HEAD --stat | tail -30                           # 大致變動規模
```

讀完 PR 描述後挑 2–3 個 hero，其餘進 bullet。**Crowdin / Dependabot / 機械 refactor 永遠進 bullet 區或省略。**

## Gold Standard：v1.1.0（使用者親自校稿後的版本）

```markdown
## What's New

Remember opening the history table and seeing nothing but a wall of names? After this update, your "Keqing" is finally more than two characters of text — HoYoWiki integration is officially here, and your tables, timelines, and share images all grew character and weapon portraits. Click any item and you get the official artwork, gallery, description, and tags; mouse-wheel zoom, double-tap to scale, ESC to close, and a one-click jump to HoYoWiki for more. The analyzer just leveled up from Excel to a full illustrated compendium 📖

Good news for streamers and screenshot folks: UI UID masking 🕶️. One toggle in Settings and your UID is clipped to just the first three digits — no more worrying about being identified mid-stream. And if you ever swap machines or reinstall, the uninstaller now politely asks "want to clear your gacha records, settings, and cache while we're at it?" 🧹 No more digging through AppData by hand.

On top of that, we also did:
- Refreshed rarity colors: brighter 5★ tones, and 1★ finally has its own color
- New "Image Cache" section in Settings: see usage, clear the gallery with one click
- Lazy-loaded gallery: nothing downloads until you open the details (your disk thanks you)
- Two rounds of Crowdin translation updates: Thai / Vietnamese / pt-BR / Ukrainian / Korean / Japanese / Spanish / French, and more
- GitHub Actions Dependabot is now tracking dependencies automatically
- New community write-up → 米遊宇宙共研社 MiYouverse Lab (https://miyouverse.reh.tw/archives/97)

## 此版本重點

還記得以前打開歷史記錄表格，滿滿一片只有名字嗎？這次更新後你的「刻晴」終於不只是兩個字——HoYoWiki 整合正式登場，表格、時間軸、分享圖通通長出角色與武器的臉。手癢點下去還有官方立繪、圖庫、描述跟標籤，滑鼠滾輪縮放、雙擊放大、ESC 關掉，一秒切換到 HoYoWiki 看更多，整個分析器瞬間從 Excel 升級成圖鑑 📖

實況主跟截圖黨福音來了：介面 UID 遮罩 🕶️。設定點一下，UID 就只剩前三碼，再也不怕直播時被認親。如果哪天想換電腦重灌，解除安裝程式會貼心問你「要不要連同抽卡記錄、設定、快取一起清掉？」🧹 終於不用自己去翻 AppData 手動刪資料夾了

除此之外，我們還做了：
- 稀有度配色重整：5★ 提亮、新增 1★ 自己的顏色
- 設定頁新增「圖片快取」區塊：看用量、一鍵清圖庫
- 圖片懶載入，不打開詳情就不下載（你的硬碟感謝你）
- 兩輪 Crowdin 翻譯更新：泰 / 越 / 葡（巴） / 烏 / 韓 / 日 / 西 / 法 等
- GitHub Actions Dependabot 上線自動追依賴
- 新增一篇社群介紹文 → 米遊宇宙共研社 MiYouverse Lab (https://miyouverse.reh.tw/archives/97)
```

**注意這份範例做對的事**：
- 中英文 hero 段落數相同（兩段）、bullet 條數相同（六條）、emoji 位置對齊（📖 / 🕶️ / 🧹）
- 開場 hook："Remember opening the history table⋯" / 「還記得以前⋯⋯滿滿一片只有名字嗎？」
- 把多個 HoYoWiki 子功能（圖示、詳情、縮放、外連）壓在同一段內
- 把「隱私遮罩」和「解除安裝詢問」綁在同段——情境上相關（資料管理 / 安心感）
- 沒有 `## 主打 / ## 體驗 / ## 底層` 之類分節
- 沒有預設塞「完整 diff」連結或防毒 disclaimer——讓使用者自己決定
- 兩個 H2 直接相鄰，**沒有** `---` 分隔線
- 第三方站名「米遊宇宙共研社 MiYouverse Lab」用「原文 英譯」雙語並列，中英版本字串相同（不要在英文版把中文站名自行翻成 "MiYou Universe Research Society" 之類的英文）

## 重點群組範例

當有多個小功能時，看怎麼把它們合進同一段：

| 主題群 | 包含的功能 |
|--------|-----------|
| 視覺化升級 | HoYoWiki 表格圖示、物品詳情 dialog、圖庫縮放 |
| 隱私 / 資料清理 | UID 遮罩、解除安裝詢問刪資料 |
| 底層變快 | 平行 worker pool、自動補資料 |
| 純功能新增 | 平均出貨抽數統計（通常單獨一段就好） |

## Common Mistakes

| ❌ 不要 | ✅ 應該 |
|--------|--------|
| 只輸出單一語言 | 永遠中英雙語，英文在上、繁中在下，兩個 H2 直接相鄰（不加 `---`） |
| 在中英之間加 `---` 水平線 | 兩個 H2 直接相鄰即可 |
| 中英文段落數 / bullet 條數不一致 | 一一對應，emoji 位置也對齊 |
| 英文版把中文站名自行翻成英文（如「米遊宇宙共研社」→ "MiYou Universe Research Society"），只留自創的英譯 | 第三方站名 / 來源用「原文 英譯」雙語並列，中英版本字串相同（如「米遊宇宙共研社 MiYouverse Lab」） |
| 整篇都是 bullet | 主打用散文，次要才 bullet |
| `### HoYoWiki 整合` / `## 主打功能` 分節 | 散文段落自帶轉場，不切標題 |
| 「本次更新包含⋯」「主要新增功能：」開場 | hook 開場（問句、痛點、callback） |
| 列每一條 commit | 只挑使用者會在意的 |
| Emoji 灑滿每行 | 每段 1–2 個，挑自然停頓處 |
| ✨ 主打 / ⚡ 底層 / 🎨 體驗 三段式 | 一段散文走完所有重點 |
| 預設加「完整 diff」連結與防毒 disclaimer | 讓使用者自己決定要不要 |
| 第三人稱客套（「使用者可以⋯」） | 第二人稱直接對讀者（「你⋯」） |
| 把 Crowdin / Dependabot / refactor 拉到 hero | 永遠進 bullet 區 |
| 英文版逐字直譯成生硬中式英文 | 重寫成自然英文，保留同樣的調皮節奏與 hook |

## 語言與標點

**英文區**
- 半形標點 . , ! ? ; : ( ) " "
- 散文內可用 em dash ` — ` 作節奏停頓（用空格包圍）
- 自然口語英文，不要把中文逐字直譯
- 雙引號用直引號 `"`，不要用花引號 `"` `"`（GitHub markdown 顯示一致性）

**繁中區**
- 繁體中文 (台灣)
- 全形標點 ，。！？；：（）「」『』、
- 散文內可用破折號 `——` 作節奏停頓
- 程式碼 / identifier 維持半形

## Google Play 更新內容

GitHub 版寫完後，**另外附上** Google Play 的英文（en-US）與繁中（zh-TW）「最新異動」，分成兩個 code block（英文在前），方便直接貼進 Play Console。

- **每個語言上限 500 字元**：寫完存成檔案，用 `node -e "console.log([...require('fs').readFileSync('<檔案>','utf8').trimEnd()].length)"` 實際算字數，回覆時附上。英文通常比繁中長很多，要以英文版為準來刪減。
- **純文字**：Play 不支援 Markdown，條列用 `•`，不要用 `-`、粗體、標題。
- **只挑 Android 使用者在意的**：Windows 專屬的項目不放。大約 5 條，Android 相關的修正優先。
- **最後一條放一句幽默的話**（例如抽卡運氣），emoji 只放在這一條；和 GitHub 版 bullet 區的最後一條用同一句。
- **空一行後附 GitHub Release 網址**：英文寫 "Full release notes: <URL>"，繁中寫「完整更新內容：<網址>」。網址格式是 `https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/tag/vX.Y.Z`，版本號還沒定案時要提醒使用者跟著改。Play 上的網址點不了，所以重點條目不能省，只放網址玩家會看不出改了什麼。
- 中英條數、順序一一對應。

範例（v1.10.0，使用者校稿後的版本；英文 495、繁中 272 字元）。範例取自鳴潮姐妹專案，寫這個專案時換成原神的用語（祈願等）與這個 repo 的網址。

```
• Fixed wireless debugging sometimes staying on after fetching records
• Fixed slow Cancel, wireless debugging reconnects and root session recovery
• Shows where to enable the developer options master switch
• Phone landscape: text fields open a full-screen input page
• Cloud sync: the latest alias change wins, even when cleared
• Luck with your pulls is not included in this update 🍀

Full release notes: https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer/releases/tag/v1.10.0
```

```
• 修正讀取喚取記錄後，部分情況下無線偵錯沒有關回去的問題
• 修正按取消要等很久、無線偵錯剛關又開就連不上、root 連線中斷後不會恢復
• 開發人員選項總開關被關閉時，會提示你去哪裡打開
• 手機橫向時點輸入框改開全螢幕輸入頁，不再被鍵盤擋住
• 雲端同步：帳號別名以最後修改的一方為準，清空也會同步
• 抽卡運氣不在本次更新範圍內，請自行努力 🍀

完整更新內容：https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer/releases/tag/v1.10.0
```

## 草稿流程

1. `git log <prev-tag>..HEAD --merges` 抓 PR 標題、`git log --oneline` 看細部，再用 `gh pr view` 讀每個 PR 的描述
2. 挑 2–3 個 hero（**合併相關的**），其餘進 bullet
3. **先寫繁中版**：把「故事」用散文寫清楚，再雕 emoji 和段落節奏
4. **再寫英文版**：對齊段落結構、bullet 條數、emoji 位置；用自然英文重寫，不逐字直譯
5. 輸出時英文在上、繁中在下，兩個 H2 直接相鄰，**不要加 `---`**
6. 另外寫 Google Play 的英文與繁中版，英文在前（見上節），實際算字數
7. 給使用者過稿
8. 若使用者改稿後風格有調整 → **回來更新這個技能的 Gold Standard 段落**（中英都要更新），下次才不會走回頭路

## 紅旗自檢

寫完前自問：
- [ ] 中英文都寫了？英文在上、繁中在下？兩個 H2 直接相鄰（**沒有** `---`）？
- [ ] 中英文段落數、bullet 條數一致？emoji 位置對齊？
- [ ] 中文站名 / 來源在英文版有保留「原文 英譯」雙語並列，不是只翻成英文？
- [ ] 各語言內是不是只有一個 H2（`## What's New` / `## 此版本重點`）？沒有別的標題？
- [ ] 主打功能是不是散文？沒被我寫成 bullet？
- [ ] 有沒有第二人稱直接對讀者？
- [ ] 是不是不小心又灑了「✨ ⚡ 🎨」三段式分節？
- [ ] Crowdin / Dependabot / 機械 refactor 有沒有乖乖待在 bullet 區？
- [ ] 英文版讀起來是自然英文，不是中式直譯？
- [ ] 每個 PR 的描述都讀過了，不是只看 commit 標題？
- [ ] 只影響單一平台的項目有標出平台？共用的沒有亂標？
- [ ] bug fix 寫成「修正了⋯」，而不是像原本就這樣設計？
- [ ] GitHub 版 bullet 區最後一條是幽默的話？和 Google Play 版最後一條是同一句？
- [ ] 有附上 Google Play 英文與繁中版？英文在前？各自不超過 500 字元（實際算過）？是純文字、最後有 GitHub Release 網址？
