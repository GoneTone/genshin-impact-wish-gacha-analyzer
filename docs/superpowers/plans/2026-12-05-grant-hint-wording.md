# 授權失敗頁「開啟方式」文字改寫 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 改寫 `setupGrantHowBody`，讓玩家不再把「USB 偵錯」當成要開的開關，並告訴找不到開關的玩家可以按「略過」。

**Architecture:** 只改 ARB 字串值，不改 key、不改 Dart。先在鳴潮 repo 翻好 31 個語系，再把同一份值逐字套到原神，並把原神 5 個語系的 `setupSkipGrant` 對齊鳴潮。

**Tech Stack:** Flutter gen-l10n（ARB）。

**Spec:** `docs/superpowers/specs/2026-12-05-grant-hint-wording-design.md`

## Global Constraints

- 只改 `setupGrantHowBody` 的值（兩個 repo）與原神 af、cs、nl、pl、ro 的 `setupSkipGrant` 值；`@` description 不動。
- 只改目前有這個 key 的 31 個 ARB，空殼語系不動。
- 給玩家看的文字說「裝置」，不說「手機」。
- 兩個 repo 的 `setupGrantHowBody` 31 個語系逐字一致；繁中、簡中、英文照下方定稿。
- 其他語系從繁中翻：品牌選單名稱（小米、OPPO／realme 兩行引號內的文字）原封沿用**鳴潮** 現有譯文；「略過」對應的詞要等於該語系 `setupSkipGrant` 按鈕的開頭；「重試」對應的詞沿用鳴潮現有譯文第 3 步的寫法。
- 每個語系維持現有的條列符號（`・` 或 `•`）與引號風格；CJK 用全形標點。
- 不要對 `.` 跑 `dart format`，只跑 `lib/ test/`。

### 定稿字串（JSON 值，`\n` 為換行）

繁中 `app_zh.arb`：
```
1. 到「開發人員選項」\n2. 依裝置品牌打開對應的開關：\n・小米：「USB 偵錯（安全性設定）」\n・OPPO／realme：「停用權限監控」\n注意：要開的不是「USB 偵錯」，是上面列出的開關。\n3. 確認無線偵錯是開著的，再回到本 App 按「重試」\n\n找不到上面的開關？請按下方的「略過」，之後每次更新時手動開啟無線偵錯即可。
```

簡中 `app_zh_Hans.arb`：
```
1. 到「开发者选项」\n2. 按设备品牌打开对应的开关：\n・小米：「USB 调试（安全设置）」\n・OPPO／realme：「禁止权限监控」\n注意：要开的不是「USB 调试」，是上面列出的开关。\n3. 确认无线调试是开着的，再回到本 App 点「重试」\n\n找不到上面的开关？请点下方的「跳过」，之后每次更新时手动开启无线调试即可。
```

英文 `app_en.arb`：
```
1. Open Developer options\n2. Turn on the switch for your device brand:\n• Xiaomi: \"USB debugging (Security settings)\"\n• OPPO / realme: \"Disable permission monitoring\"\nNote: turn on the switch listed above, not \"USB debugging\".\n3. Make sure wireless debugging is on, then come back and tap Retry\n\nCan't find the switch above? Tap Skip below and turn on wireless debugging yourself each update.
```

## Review Focus

- 「注意」那行在任何語系都不能讀成「USB 偵錯也要開」（例如英文 "not only USB debugging"、繁中「只開 USB 偵錯沒有用」都算錯）。
- 「略過」對應詞若和按鈕文字對不上，玩家找不到按鈕：逐一對照 `setupSkipGrant`。
- 某語系把「手機」譯成 phone 類字眼（英文 phone、日文 スマホ 等）：一律用 device／デバイス 這類詞。
- 字串變長後，授權失敗頁在小尺寸行動裝置上溢出：`test/pages/phone_layout_pages_test.dart` 的 `grantFailed` 案例要綠。
- ARB JSON 跳脫錯誤（英文的 `\"`、`\n`）導致 gen-l10n 失敗。

---

### Task 1: 鳴潮 repo 改字串（譯文來源）

**Files:**
- Modify: `E:\IdeaProjects\wuthering-waves-convene-gacha-analyzer\lib\l10n\app_*.arb`（31 個含 `setupGrantHowBody` 的檔案）
- Test: `test/pages/log_access_setup_page_test.dart`、`test/pages/phone_layout_pages_test.dart`（既有，不改）

**Interfaces:**
- Produces: 31 個語系 `setupGrantHowBody` 的新值，Task 2 逐字照抄。

- [ ] **Step 1:** 先改 `app_zh.arb`，再改 `app_zh_Hans.arb`、`app_en.arb`，值照「定稿字串」。
- [ ] **Step 2:** 其餘 28 個語系依 Global Constraints 從繁中翻譯並替換值。只換值那一行，檔案其他內容、行尾（LF）、檔尾都不動。
- [ ] **Step 3: 驗證全形標點與禁用字**

Run: `grep -h '"setupGrantHowBody"' lib/l10n/app_zh.arb lib/l10n/app_zh_Hans.arb | grep -c '手機\|手机'`
Expected: `0`

用 PowerShell 逐字比對繁中值與定稿（記憶：全／半形標點要靠 codepoint 驗證，不要肉眼看）。

- [ ] **Step 4: 重新產生 l10n 並跑檢查**

Run: `fvm flutter gen-l10n && fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test`
Expected: gen-l10n 無錯；`No issues found!`；`All tests passed!`

- [ ] **Step 5: 在模擬器看一次**

在 Android 模擬器用 debug 版（實機要等使用者明講可以才用）進到授權失敗頁（可用設定頁「重試授權」進入），直向、橫向各截一張圖，確認文字完整、沒有溢出。

- [ ] **Step 6: Commit（PowerShell，GPG 簽章）**

```
git add lib/l10n
git commit -m "fix(l10n): clarify grant-failed hint so players stop enabling USB debugging"
```

### Task 2: 原神 repo 套用並對齊

**Files:**
- Modify: `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer\lib\l10n\app_*.arb`（31 個）

**Interfaces:**
- Consumes: Task 1 的 31 個語系 `setupGrantHowBody` 值（逐字相同）。

- [ ] **Step 1:** 31 個語系的 `setupGrantHowBody` 值換成鳴潮 Task 1 的值。
- [ ] **Step 2:** af、cs、nl、pl、ro 的 `setupSkipGrant` 值換成鳴潮同語系的值。
- [ ] **Step 3: 驗證兩邊一致**

Run（在 `E:\IdeaProjects`）：
`for k in setupGrantHowBody setupSkipGrant; do diff <(cd genshin_impact_wish_gacha_analyzer; for f in lib/l10n/*.arb; do grep "\"$k\"" $f; done) <(cd wuthering-waves-convene-gacha-analyzer; for f in lib/l10n/*.arb; do grep "\"$k\"" $f; done) && echo "$k SAME"; done`
Expected: `setupGrantHowBody SAME` 與 `setupSkipGrant SAME`

- [ ] **Step 4:** 同 Task 1 Step 4、Step 5，在原神 repo 執行。
- [ ] **Step 5: Commit**

```
git add lib/l10n
git commit -m "fix(l10n): clarify grant-failed hint and align skip label with the sister app"
```

### 收尾（不在執行範圍，由使用者決定時機）

- 兩個 repo 各開一個 PR（標題英文，描述繁中）。
- PR 併入後看下一個 Crowdin l10n PR，如果把譯文蓋回舊的，才用 `-b master` 補傳；沒被蓋就不用處理。
