# Dependabot PR 批次合併 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 15 個 Dependabot PR 的升版整合到 `chore/deps-bump` 分支，以一個 PR 合進 master，CI 全綠。

**Architecture:** 依序 cherry-pick 各 PR 的單一 commit；lock 檔衝突一律以目前分支版本為基礎，用 `pub get`／`cargo update --precise` 重新產生，不手動合併。本機驗證比 CI 多做一項 `cargo check`。

**Tech Stack:** git、gh、FVM（Flutter 3.47.5）、cargo。

**Spec:** `docs/superpowers/specs/2026-12-04-dependabot-bulk-bump-design.md`

## Global Constraints

- 一般分支 `chore/deps-bump`，從最新 master 開出；不要使用 worktree。
- Flutter／Dart 指令一律走 `fvm`；`dart format` 只對 `lib/ test/` 執行。
- 不納入 PR 182，也不要動它（不留言、不關閉）。
- 不修改 `dependabot.yml`，也不升級 Flutter。
- 某個套件升版後 analyze 或 test 壞掉、且無法以小幅修正呼叫端解決時：撤掉該 cherry-pick、保留原 PR 開著，並在新 PR 描述中說明原因。
- commit 和 PR 標題用英文 conventional commits；PR 描述用繁中全形標點，不要用「#數字」指稱章節；PR 描述結尾附 `🤖 Generated with [Claude Code](https://claude.com/claude-code)`。
- commit 用 PowerShell 執行（Git Bash 的 GPG 會失敗），不要跳過簽章或 hooks。
- 不要主動 `git push` 到 master；推送的是 `chore/deps-bump` 分支（開 PR 必須推送）。

## 目標版本表

| PR | 生態系 | 套件 | 目標版本 | head commit |
|---|---|---|---|---|
| 157 | pub | flutter_secure_storage | 10.3.4 | 3e2b27e8f7 |
| 159 | pub | url_launcher | 6.3.3 | 6d91f03d62 |
| 161 | pub | shared_preferences | 2.5.6 | 3b12327d9b |
| 169 | pub | crypto | 3.0.8 | 6eb711e3bc |
| 170 | pub | googleapis_auth | 2.3.7 | 2e07937bcd |
| 171 | pub | flutter_riverpod | 3.5.0 | e7b30b500c |
| 172 | pub | go_router | 18.1.4 | 22289be801 |
| 173 | pub | synchronized | 3.6.1+1 | 97dbbf0e0f |
| 174 | pub | fl_chart | 1.3.1 | e70b2752cb |
| 183 | pub | image | 4.13.1 | fe7f16caaa |
| 184 | pub | googleapis | 19.0.0 | f95601f87f |
| 155 | cargo | hyper-rustls | 0.27.10 | 648bbb08e4 |
| 164 | cargo | tokio | 1.54.1 | 804f476bf1 |
| 167 | cargo | rustls | 0.23.46 | 5d0de53339 |
| 181 | actions | actions/download-artifact | v8 | 7ab188d636 |

head commit 只是參考值。執行前先用 `gh pr view <n> --json commits -q '.commits[-1].oid'` 重新取一次，Dependabot 可能已經 rebase 過。

## Review Focus

1. **lock 檔重新產生後版本跑掉**：`pub get` 可能解析出比目標更新或更舊的版本。每次重新產生後都要核對 lock 裡的版本等於目標版本表（Task 2、3 的核對步驟）。
2. **lock 檔裡出現意料外的大量變動**：重新產生 lock 時，如果無關套件也被升版，會擴大這次的風險面。最終 diff 中 lock 檔的變動應該只有目標套件和它們必要的傳遞相依（Task 4 的 diff 檢查）。
3. **Rust 編譯**：CI 不會編譯 `rust/`，所以本機的 `cargo check` 是唯一的編譯保證（Task 3）。
4. **release workflow**：download-artifact v8 只有發版時才會跑到。確認 `release.yml` 裡的兩個 upload-artifact 都沒有設定 `archive: false`，下載行為才不會改變（Task 4）。
5. **PR 182 被誤帶進來**：確認最終 diff 裡沒有 `window_manager`、`screen_retriever`、`nativeapi` 的變動（Task 4）。

---

### Task 1: 建立分支並提交設計文件

**Files:**
- Add: `docs/superpowers/specs/2026-12-04-dependabot-bulk-bump-design.md`
- Add: `docs/superpowers/plans/2026-12-04-dependabot-bulk-bump.md`

- [ ] **Step 1：開分支**

Run: `git checkout master && git pull --ff-only && git checkout -b chore/deps-bump`
Expected: `Switched to a new branch 'chore/deps-bump'`

- [ ] **Step 2：提交設計文件和計畫（PowerShell）**

```powershell
git add docs/superpowers/specs/2026-12-04-dependabot-bulk-bump-design.md docs/superpowers/plans/2026-12-04-dependabot-bulk-bump.md
git commit -m "docs(superpowers): add dependabot bulk bump design and plan" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 2: cherry-pick pub 的 11 個 PR

**Files:** `pubspec.yaml`、`pubspec.lock`

- [ ] **Step 1：抓取所有 Dependabot 分支**

Run: `git fetch origin 'refs/heads/dependabot/*:refs/remotes/origin/dependabot/*'`

- [ ] **Step 2：依 PR 編號由小到大，逐一 cherry-pick**（157、159、161、169、170、171、172、173、174、183、184）

Run: `git cherry-pick <head commit>`

- 沒有衝突：直接進下一個。
- `pubspec.lock` 衝突：執行 `git checkout --ours pubspec.lock`，確認 `pubspec.yaml` 已經是該 PR 的新下限，再跑 `fvm flutter pub get`，然後 `git add pubspec.yaml pubspec.lock` 和 `git cherry-pick --continue --no-edit`（在 PowerShell 執行，因為會觸發簽章）。
- `pubspec.yaml` 衝突（理論上不會，因為各 PR 改的是不同行）：保留兩邊的版本下限。

- [ ] **Step 3：核對 lock 版本**

Run: `grep -A6 -E "^  (flutter_secure_storage|url_launcher|shared_preferences|crypto|googleapis_auth|flutter_riverpod|go_router|synchronized|fl_chart|image|googleapis):" pubspec.lock | grep -E "^  [a-z_]+:|version:"`
Expected: 每個套件的 `version` 都等於目標版本表。若 `pub get` 解析出較舊的版本，改跑 `fvm flutter pub upgrade <pkg>` 後再核對一次。

- [ ] **Step 4：驗證**

Run: `fvm dart format --output=none --set-exit-if-changed lib/ test/; fvm flutter analyze; fvm flutter test`
Expected: format 沒有變動、`No issues found!`、`All tests passed!`。失敗時，先用 `git bisect` 或逐一 revert 找出是哪個套件造成的，再依 Global Constraints 的撤除規則處理。

### Task 3: cherry-pick cargo 的 3 個 PR

**Files:** `rust/Cargo.lock`（若 PR 有改 `rust/Cargo.toml`，那個檔也會一起變動）

- [ ] **Step 1：依序 cherry-pick 155、164、167**

`rust/Cargo.lock` 衝突時：執行 `git checkout --ours rust/Cargo.lock`，再到 `rust/` 跑 `cargo update -p <crate> --precise <目標版本>`（hyper-rustls 0.27.10、tokio 1.54.1、rustls 0.23.46），然後 `git add` 並在 PowerShell 執行 `git cherry-pick --continue --no-edit`。

- [ ] **Step 2：核對版本**

Run: `grep -A1 -E '^name = "(hyper-rustls|tokio|rustls)"$' rust/Cargo.lock`
Expected: 三個套件的版本都等於目標版本表（`rustls` 可能同時存在多個版本，只要有目標版本即可）。

- [ ] **Step 3：編譯檢查**

Run: `cd rust && cargo check`
Expected: `Finished` 且沒有 error。

### Task 4：cherry-pick actions PR 並做最終檢查

**Files:** `.github/workflows/release.yml`

- [ ] **Step 1：cherry-pick 181**

Run: `git cherry-pick 7ab188d636`（以重新取得的 SHA 為準）
Expected: `release.yml` 中兩處 `download-artifact@v7` 都變成 `@v8`。

- [ ] **Step 2：確認上傳仍是 zip**

Run: `grep -n "archive:" .github/workflows/release.yml`
Expected: 沒有輸出。

- [ ] **Step 3：檢查整體 diff**

Run: `git diff --stat master...HEAD; git diff master...HEAD -- pubspec.lock | grep -E "^[+-]    version:" | wc -l; git diff master...HEAD | grep -cE "window_manager|screen_retriever|nativeapi"`
Expected: 只動到 `pubspec.yaml`、`pubspec.lock`、`rust/Cargo.lock`（可能還有 `rust/Cargo.toml`）、`release.yml` 和兩份文件。lock 的版本變動行數合理（目標套件加上少量傳遞相依）；PR 182 相關的關鍵字數量為 0。

- [ ] **Step 4：完整驗證**（再跑一次 Task 2 Step 4 和 Task 3 Step 3）

Expected: 全部通過。

### Task 5：開 PR、合併、收尾

- [ ] **Step 1：推送分支並開 PR**

Run: `git push -u origin chore/deps-bump`。接著開 PR，標題為 `chore(deps): bump pub, cargo and actions dependencies`。PR 描述用繁中，列出納入的 15 個 PR 與各自的版本、說明 PR 182 被排除的原因（需要 Flutter 3.50），並附上合併後建議實測的流程：抓祈願網址、雲端同步、開外部連結、設定與憑證保存，以及下次發版時留意 release workflow 的 artifact 下載。開完 PR 後連結它。

- [ ] **Step 2：等 CI**

Expected: `quality` check 為 SUCCESS。失敗時讀 CI log 修正後重新推送，不要跳過 hooks。

- [ ] **Step 3：合併**

CI 綠燈後用 merge commit 合併（不要用 squash），讓每個套件的 commit 保留在 master 上，之後可以單獨 revert。過去的 Dependabot PR 也都是用 merge commit 合併。

- [ ] **Step 4：確認 Dependabot PR 已關閉**

Run: `gh pr list --author "app/dependabot" --state open --json number -q '.[].number'`
Expected: 只剩 182，其他的 PR 最晚約一天內會被 Dependabot 自動關閉。若還有沒被關的，留言 `@dependabot recreate` 或手動關閉，並在關閉時附上說明。
