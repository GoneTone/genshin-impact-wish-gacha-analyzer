# 擷取中途當掉後還原代理設定 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 擷取中途當掉後，下次啟動把系統代理還原成擷取前的設定，而不是一律關掉。

**Architecture:** `sys_proxy::apply()` 改 registry 前先把原設定寫成純文字備份檔；`SysProxyGuard` 還原成功才刪檔；`cleanup_stale()` 依「registry 是否仍指向我們」與「有無備份檔」四種組合決定動作。判斷邏輯與檔案讀寫抽成純函式做單元測試，registry 部分不測。

**Tech Stack:** Rust（crate `genshin_capture_core`、`windows` 0.62、`tracing`、dev-dep `tempfile`）、Inno Setup。

**Spec:** `docs/superpowers/specs/2026-12-14-restore-proxy-after-crash-design.md`

## Global Constraints

- 備份檔路徑：`%APPDATA%\genshin_impact_wish_gacha_analyzer\proxy_backup.txt`（與 `ca\` 同層）。
- 檔案格式：第一行 `enable=<u32>`，第二行 `server=<值>`；`server` 為 `None` 時不寫第二行。寫入用 `\n`。
- 不新增任何 crate 依賴。
- FRB 對外簽名 `cleanup_stale_proxy() -> Result<bool>` 不變，不重跑 codegen，Dart 端不改。
- 新增的 log／錯誤訊息用英文，不把代理位址寫進 log。
- 測試不改 `APPDATA` 環境變數、不碰真實 registry；檔案 helper 吃路徑參數，用 `tempfile::tempdir()`。
- 所有宣告都要一行 `///` dartdoc 風格的中文 doc comment（CLAUDE.md），標點用全形。
- `scripts/build_installer/installer.iss` 本機是 CRLF，編輯後要保持 CRLF。

## Review Focus

- `ProxyServer` 可能是 `http=1.2.3.4:80;https=1.2.3.4:443` 這種含 `=`、`;` 的值：解碼只切第一個 `=`，原樣還原。→ Task 1 `backup_roundtrip_server_with_equals`。
- `enable=0` 但 `server` 有值（Clash 關閉後的常見狀態）：備份與還原都要保留 `server`。→ Task 1 `backup_roundtrip_disabled_with_server`。
- 備份檔損毀、空白或被手動改過：視同沒有備份，不能 panic，也不能寫出奇怪的值。→ Task 1 `decode_rejects_malformed`。
- 當掉後使用者已自己改過代理：不能用舊備份蓋掉。→ Task 1 `stale_backup_but_not_ours_drops_backup_only`。
- 開始擷取時 registry 已經指向 `127.0.0.1:18080`（殘留）：不能把自己存成原設定。→ Task 1 `state_to_save_*`。

---

### Task 1: 備份檔與判斷邏輯（純函式）

**Files:**
- Modify: `rust/src/ca.rs`（抽出 `data_dir()`，`ca_dir()` 改用它）
- Modify: `rust/src/sys_proxy.rs`（新增函式與 `#[cfg(test)] mod tests`）

**Interfaces:**
- Produces（`ca.rs`）：`pub fn data_dir() -> Result<PathBuf>`，回傳並建立 `%APPDATA%\genshin_impact_wish_gacha_analyzer`；`ca_dir()` = `data_dir()?.join("ca")` 再 `create_dir_all`，行為不變。
- Produces（`sys_proxy.rs`）：
  - `SavedProxyState` 加 `#[derive(PartialEq, Eq)]`。
  - `const BACKUP_FILE_NAME: &str = "proxy_backup.txt";`
  - `fn encode_backup(state: &SavedProxyState) -> String`
  - `fn decode_backup(text: &str) -> Option<SavedProxyState>`：第一行必須是 `enable=` 加可解析的 `u32`；第二行若存在必須以 `server=` 開頭，取第一個 `=` 之後全部；多餘行或格式不符回 `None`。用 `lines()` 讀，CRLF 也能解。
  - `fn write_backup(path: &Path, state: &SavedProxyState) -> Result<()>`
  - `fn read_backup(path: &Path) -> Option<SavedProxyState>`：檔案不存在或解不開都回 `None`。
  - `fn remove_backup(path: &Path) -> Result<()>`：`NotFound` 視為成功。
  - `fn points_to(state: &SavedProxyState, target: &str) -> bool`：`enable == 1 && server == Some(target)`（就是現在 `cleanup_stale` 的條件）。
  - `fn state_to_save(current: SavedProxyState, existing_backup: Option<SavedProxyState>, target: &str) -> SavedProxyState`：`current` 不指向 `target` → `current`；指向 → `existing_backup` 或 `SavedProxyState { enable: 0, server: None }`。
  - `enum StaleAction { Restore(SavedProxyState), Disable, DropBackupOnly, Nothing }`（`#[derive(Debug, PartialEq, Eq)]`）
  - `fn decide_stale(current: &SavedProxyState, backup: Option<SavedProxyState>, target: &str) -> StaleAction`：依 spec 表格（指向＋有檔→`Restore`；不指向＋有檔→`DropBackupOnly`；指向＋無檔→`Disable`；都沒有→`Nothing`）。

- [ ] **Step 1: 寫失敗測試**（`sys_proxy.rs` 底部 `mod tests`，`const T: &str = "127.0.0.1:18080";`）

```rust
fn s(enable: u32, server: Option<&str>) -> SavedProxyState {
    SavedProxyState { enable, server: server.map(str::to_owned) }
}

#[test] fn backup_roundtrip_enabled() {
    let st = s(1, Some("127.0.0.1:7890"));
    assert_eq!(encode_backup(&st), "enable=1\nserver=127.0.0.1:7890\n");
    assert_eq!(decode_backup(&encode_backup(&st)), Some(st));
}
#[test] fn backup_roundtrip_no_server() {
    let st = s(0, None);
    assert_eq!(encode_backup(&st), "enable=0\n");
    assert_eq!(decode_backup(&encode_backup(&st)), Some(st));
}
#[test] fn backup_roundtrip_disabled_with_server() {
    let st = s(0, Some("127.0.0.1:7890"));
    assert_eq!(decode_backup(&encode_backup(&st)), Some(st));
}
#[test] fn backup_roundtrip_server_with_equals() {
    let st = s(1, Some("http=1.2.3.4:80;https=1.2.3.4:443"));
    assert_eq!(decode_backup(&encode_backup(&st)), Some(st));
}
#[test] fn decode_accepts_crlf() {
    assert_eq!(decode_backup("enable=1\r\nserver=a:1\r\n"), Some(s(1, Some("a:1"))));
}
#[test] fn decode_rejects_malformed() {
    for bad in ["", "enable=x\n", "server=a:1\n", "enable=1\nfoo=bar\n", "enable=1\nserver=a\nextra\n"] {
        assert_eq!(decode_backup(bad), None, "{bad:?}");
    }
}
#[test] fn backup_file_write_read_remove() {
    let dir = tempfile::tempdir().unwrap();
    let p = dir.path().join(BACKUP_FILE_NAME);
    assert_eq!(read_backup(&p), None);
    write_backup(&p, &s(1, Some("a:1"))).unwrap();
    assert_eq!(read_backup(&p), Some(s(1, Some("a:1"))));
    remove_backup(&p).unwrap();
    assert!(!p.exists());
    remove_backup(&p).unwrap(); // 不存在也成功
}
#[test] fn read_backup_malformed_file_is_none() {
    let dir = tempfile::tempdir().unwrap();
    let p = dir.path().join(BACKUP_FILE_NAME);
    std::fs::write(&p, "garbage").unwrap();
    assert_eq!(read_backup(&p), None);
}
#[test] fn state_to_save_keeps_foreign_state() {
    assert_eq!(state_to_save(s(1, Some("a:1")), None, T), s(1, Some("a:1")));
}
#[test] fn state_to_save_reuses_existing_backup_when_already_ours() {
    assert_eq!(state_to_save(s(1, Some(T)), Some(s(1, Some("a:1"))), T), s(1, Some("a:1")));
}
#[test] fn state_to_save_falls_back_to_disabled_when_already_ours() {
    assert_eq!(state_to_save(s(1, Some(T)), None, T), s(0, None));
}
#[test] fn stale_ours_with_backup_restores() {
    assert_eq!(decide_stale(&s(1, Some(T)), Some(s(1, Some("a:1"))), T), StaleAction::Restore(s(1, Some("a:1"))));
}
#[test] fn stale_backup_but_not_ours_drops_backup_only() {
    assert_eq!(decide_stale(&s(1, Some("b:2")), Some(s(1, Some("a:1"))), T), StaleAction::DropBackupOnly);
}
#[test] fn stale_ours_without_backup_disables() {
    assert_eq!(decide_stale(&s(1, Some(T)), None, T), StaleAction::Disable);
}
#[test] fn stale_nothing() {
    assert_eq!(decide_stale(&s(0, Some(T)), None, T), StaleAction::Nothing);
}
```

- [ ] **Step 2: 跑測試確認失敗**

Run: `cd rust && cargo test sys_proxy`
Expected: 編譯失敗，找不到 `encode_backup` 等函式。

- [ ] **Step 3: 實作 Interfaces 列出的 `data_dir()` 與 `sys_proxy.rs` 函式**

`ca_dir()` 的 doc comment 保留解除安裝程式的同步提醒；`data_dir()` 的 doc comment 註明 `proxy_backup.txt` 也放這裡、解除安裝程式會刪。

- [ ] **Step 4: 跑測試確認通過**

Run: `cd rust && cargo test`
Expected: 全部通過（含 `ca.rs` 既有測試）。

- [ ] **Step 5: Commit**（PowerShell，GPG 簽章）

```
git add -- rust/src/ca.rs rust/src/sys_proxy.rs
git commit -m "feat(proxy): add proxy backup file format and stale-cleanup decision"
```

---

### Task 2: 接上 apply／cleanup_stale／Drop 與解除安裝程式

**Files:**
- Modify: `rust/src/sys_proxy.rs`
- Modify: `scripts/build_installer/installer.iss`（`RemoveCaArtifacts`，約第 260-264 行）

**Interfaces:**
- Consumes：Task 1 全部函式、`crate::ca::data_dir()`。
- Produces：`apply(addr: &str) -> Result<SysProxyGuard>`、`cleanup_stale(target: &str) -> Result<bool>` 簽名不變。`SysProxyGuard` 加欄位 `backup_path: Option<PathBuf>`。
- 新增私有 `fn backup_path() -> Result<PathBuf>` = `data_dir()?.join(BACKUP_FILE_NAME)`。

- [ ] **Step 1: 改 `apply()`**

順序：`read_state()` → 取 `backup_path()` 與 `read_backup()` → `saved = state_to_save(current, existing, addr)` → `write_backup()`（`backup_path()` 或 `write_backup` 失敗時 `tracing::warn!("proxy backup write failed; crash recovery will fall back to disabling the proxy", ...)` 帶錯誤，`backup_path` 設 `None`，繼續）→ `write_state(1, Some(addr))` → 廣播。廣播失敗的 rollback 成功後也要 `remove_backup`。guard 帶 `saved` 與 `backup_path`。

- [ ] **Step 2: 改 `Drop for SysProxyGuard`**

`write_state(saved...)` 成功才 `remove_backup`（失敗只 `tracing::warn!`）；`write_state` 失敗時 `tracing::warn!("proxy restore on capture stop failed; keeping backup for next startup", ...)`，不刪檔。廣播照舊。

- [ ] **Step 3: 改 `cleanup_stale()`**

`read_state()`，`backup_path()` 失敗就當作無備份；`decide_stale()` 後：
- `Restore(s)`：`write_state(s.enable, s.server.as_deref())` → 廣播 → `remove_backup` → `Ok(true)`
- `Disable`：照現在的 `write_state(0, None)` → 廣播 → `Ok(true)`
- `DropBackupOnly`：`remove_backup` → `Ok(false)`
- `Nothing`：`Ok(false)`
- 讀到備份檔但解不開（檔案存在、`read_backup` 回 `None`）時一併刪檔，避免每次啟動都卡著。

更新 `cleanup_stale` 與 `apply` 的 doc comment，說明備份檔還原規則。

- [ ] **Step 4: 改 `installer.iss`**

`RemoveDir(CaParentDir)` 前加 `DeleteFile(CaParentDir + '\proxy_backup.txt');`，第 263 行註解改成「上層資料夾只放 ca 與 proxy_backup.txt；空了才移除…」。保持 CRLF（改完用 `git diff` 確認沒有整檔換行變更）。

- [ ] **Step 5: 驗證**

Run: `cd rust && cargo test && cargo clippy --all-targets`，Expected：測試全過、無新警告。
Run: `fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`）。
Run: `fvm flutter build windows --debug`，Expected：建置成功（cargokit 會編 Rust）。

- [ ] **Step 6: Commit**

```
git add -- rust/src/sys_proxy.rs scripts/build_installer/installer.iss
git commit -m "fix(proxy): restore the original proxy from a backup file after a crash"
```

---

### Task 3: 實機當掉測試（使用者已同意在這台電腦做）

- [ ] **Step 1: 記下目前代理設定**

`Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' | Select ProxyEnable, ProxyServer, AutoConfigURL`，結果存到 scratchpad。

- [ ] **Step 2: 設假代理** `ProxyEnable=1`、`ProxyServer=127.0.0.1:7890`。

- [ ] **Step 3:** 用 Task 2 的 debug build 啟動 App，開始擷取；確認 registry 變成 `127.0.0.1:18080`、`%APPDATA%\genshin_impact_wish_gacha_analyzer\proxy_backup.txt` 內容為 `enable=1` / `server=127.0.0.1:7890`。

- [ ] **Step 4:** `Stop-Process` 強制結束 App（只結束這次啟動的那個 process id）。

- [ ] **Step 5:** 重開 App，確認 registry 回到 `1` / `127.0.0.1:7890`、備份檔已刪除、log 有 `cleanup_stale_proxy: stale proxy detected and reset`。

- [ ] **Step 6:** 正常流程回歸：再擷取一次並正常停止，確認 registry 回到 `127.0.0.1:7890`、備份檔不存在。

- [ ] **Step 7:** 把代理設定還原成 Step 1 記下的值（`ProxyServer` 原本不存在就刪掉該值），再讀一次確認一致。
