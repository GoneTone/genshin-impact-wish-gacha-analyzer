# Windows 單一執行個體 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 同一個 exe 在 Windows 上只能開一份，重複啟動時把已開那份帶到前景、第二份立即結束。

**Architecture:** 在 `windows/runner/` 新增 `single_instance.{h,cpp}`，`wWinMain` 一開頭（Flutter 引擎啟動前）以「exe 完整路徑衍生的具名 mutex」判斷重複；重複時列舉頂層視窗，找「同 exe 路徑行程」的 Flutter runner 視窗並帶到前景。鳴潮版先做、驗證後原樣移植到原神版。

**Tech Stack:** C++17、Win32 API（kernel32／user32），Flutter Windows runner CMake。

**Spec:** `docs/superpowers/specs/2026-12-12-windows-single-instance-design.md`

## Global Constraints

- 只改 `windows/runner/`；不改 Dart、`installer.iss`、軟體內更新流程。
- 判斷重複的單位＝本 exe 完整路徑；開發版（`build\...`）與安裝版、鳴潮版與原神版都必須能同時開。
- 寧可短暫兩份，也不能讓 App 打不開：任何判斷失敗一律「照常啟動」。
- 不強制顯示尚未顯示（仍在啟動）的視窗；視窗顯示由 Dart 端 `windowManager.show()` 控制。
- 程式碼註解用繁體中文全形標點、節制使用；commit message 英文 conventional commits；不 push。
- commit 前依 CLAUDE.md 跑 `fvm dart format lib/ test/`、`fvm flutter analyze`（`No issues found!`）、`fvm flutter test`（`All tests passed!`），先確認結束碼為 0 再另步 commit。
- 會改變前景視窗、最小化視窗的實機檢查，執行前先徵得使用者同意。

## Review Focus

1. **首份最小化或被蓋住時再開** → 首份還原並到前景（Task 1 驗證 V2、V3）。
2. **首份仍在啟動（視窗尚未顯示）時再開** → 第二份結束，首份照常以正確的最大化狀態顯示（Task 1 驗證 V4）。
3. **軟體內更新後重新開啟** → 舊版關閉中 mutex 尚在、找不到視窗時照常啟動，App 一定會出現（Task 1 驗證 V6）。
4. **同一個 exe 以不同大小寫或 8.3 短路徑啟動** → 仍視為同一份（Task 1 實作：路徑先 `GetLongPathNameW` 再轉小寫，比對不分大小寫；驗證 V5）。
5. **首份以系統管理員身分執行、第二份為一般權限** → `CreateMutexW` 回 `NULL` 且 `ERROR_ACCESS_DENIED` 也算「已有一份」，照樣找視窗帶到前景；找不到就照常啟動（Task 1 實作）。

---

### Task 1: 鳴潮版單一執行個體

**Files:**
- Create: `windows/runner/single_instance.h`
- Create: `windows/runner/single_instance.cpp`
- Modify: `windows/runner/CMakeLists.txt`（`add_executable` 來源清單加 `"single_instance.cpp"`）
- Modify: `windows/runner/main.cpp`
- 一併 commit：`docs/superpowers/specs/2026-12-12-windows-single-instance-design.md`、本計畫檔

**Interfaces:**
- Produces：

```cpp
// single_instance.h
// 已有同一個 exe 的執行個體在跑、且已把它交給前景（或它仍在啟動）時回傳 true，
// 呼叫端應直接結束；否則回傳 false 照常啟動。成功取得的 mutex 由本函式持有到行程結束。
bool HandOffToRunningInstance();
```

- [ ] **Step 1: 實作 `single_instance.cpp`**

  依序：
  1. `GetModuleFileNameW` 取本 exe 路徑（緩衝 32768 wchar），`GetLongPathNameW` 正規化，再 `CharLowerBuffW` 轉小寫，作為比對與雜湊用的鍵。任一步失敗 → 回 `false`。
  2. mutex 名稱：`L"Local\\FlutterRunnerSingleInstance-"` ＋ 鍵的 FNV-1a 64 位元雜湊（16 位小寫十六進位）。兩個專案共用同一前綴即可，路徑不同雜湊就不同。
  3. `CreateMutexW(nullptr, FALSE, name)`：回非 `NULL` 且 `GetLastError() != ERROR_ALREADY_EXISTS` → 這是第一份，handle 刻意不關（存到 static），回 `false`。回非 `NULL` 且 `ERROR_ALREADY_EXISTS`，或回 `NULL` 且 `ERROR_ACCESS_DENIED` → 視為已有一份，進入第 4 步。其他錯誤 → 回 `false`。
  4. `EnumWindows` 找第一個符合的頂層視窗：`GetClassNameW` 等於 `L"FLUTTER_RUNNER_WIN32_WINDOW"`（與 `win32_window.cpp` 的 `kWindowClassName` 相同，註解註明須同步）、所屬 PID 不是自己、`OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION)`＋`QueryFullProcessImageNameW` 得到的路徑經同樣正規化後與鍵相等（`CompareStringOrdinal(..., TRUE)`）。
  5. 找不到 → 回 `false`（照常啟動）。找到但 `!IsWindowVisible` → 不碰它，回 `true`。找到且可見 → `IsIconic` 時 `ShowWindow(SW_RESTORE)`，再 `SetForegroundWindow`，回 `true`。

- [ ] **Step 2: 接到 `main.cpp` 與 CMake**

  `wWinMain` 第一行（`AttachConsole` 之前）：`if (HandOffToRunningInstance()) return EXIT_SUCCESS;`。`CMakeLists.txt` 來源清單加 `"single_instance.cpp"`。

- [ ] **Step 3: 建置 release**

  Run: `.\scripts\build_installer\build_release.ps1`
  Expected: 建置成功並產出安裝檔（腳本已處理 STL1011 的 `CL` 注入）。

- [ ] **Step 4: 實機驗證（release 版；會動到前景的項目先問使用者）**

  用 `build\windows\x64\runner\Release\` 的 exe 與安裝後的 exe 檢查：
  - V1 連續啟動兩次 → `Get-Process` 依 `Path` 篩選只剩一個行程。
  - V2 首份最小化（user32 `ShowWindow(SW_MINIMIZE)`）後再啟動 → 首份 `IsIconic` 為 false 且 `GetForegroundWindow` 是它。
  - V3 首份被其他視窗蓋住時再啟動 → 首份成為前景。
  - V4 啟動後立刻（< 300ms）再啟動一次 → 只剩一份，且首份最大化狀態正確還原（先在 App 內設成最大化並關閉再測）。
  - V5 以全大寫路徑、以 8.3 短路徑各啟動一次第二份 → 都被擋下。
  - V6 軟體內更新：暫改 `pubspec.yaml` 為較舊版號建置安裝，在 App 內更新回正式版 → 更新後 App 自動重新出現（此步需使用者在 App 內按更新）。
  - V7 `fvm flutter run -d windows`（debug）與已安裝正式版同時開 → 兩者都在。
  - V8 已安裝的原神版（尚未改）與鳴潮版同時開 → 兩者都在。

- [ ] **Step 5: 提交前檢查**

  Run: `fvm dart format lib/ test/`、`fvm flutter analyze`、`fvm flutter test`
  Expected: 無格式變更、`No issues found!`、`All tests passed!`，結束碼皆 0。

- [ ] **Step 6: Commit**

```bash
git add windows/runner/single_instance.h windows/runner/single_instance.cpp windows/runner/CMakeLists.txt windows/runner/main.cpp docs/superpowers/specs/2026-12-12-windows-single-instance-design.md docs/superpowers/plans/2026-12-12-windows-single-instance.md
git commit -m "feat(windows): allow only one running instance per executable"
```

### Task 2: 移植到原神版

**Files:**（皆在 `E:\IdeaProjects\genshin_impact_wish_gacha_analyzer`，先從其預設分支開 `feat/windows-single-instance`）
- Create: `windows/runner/single_instance.h`、`windows/runner/single_instance.cpp`（與 Task 1 逐字相同）
- Modify: `windows/runner/CMakeLists.txt`、`windows/runner/main.cpp`（同 Task 1 Step 2）
- 複製設計文件與本計畫到該專案 `docs/superpowers/specs/`、`docs/superpowers/plans/`

**Interfaces:**
- Consumes：Task 1 的 `HandOffToRunningInstance()`，檔案原樣複製。

- [ ] **Step 1: 複製檔案並接線**（確認兩邊 `win32_window.cpp` 的 `kWindowClassName` 相同）
- [ ] **Step 2: 用該專案的 `scripts\build_installer\build_release.ps1` 建置 release**，Expected：建置成功
- [ ] **Step 3: 實機驗證** Task 1 的 V1–V7（換成原神版路徑），再加 V8'：兩個都已改版的 App 同時開 → 兩者都在、互不干擾
- [ ] **Step 4: 該專案的提交前檢查**（同 Task 1 Step 5）
- [ ] **Step 5: Commit**（同一則 commit message）
