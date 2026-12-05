# 無線偵錯連不上：分開畫面、補 log、改連 Wi‑Fi IP Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 配對成功但連不上無線偵錯時顯示正確的畫面、log 記下失敗原因，並在 `127.0.0.1` 連不上時改連 Wi‑Fi IP。

**Architecture:** `flutter_adb_session.dart` 的 `connectFlutterAdb` 改成「每個位址先 TCP 試連、通了才握手、失敗換下一個位址」，位址清單＝`127.0.0.1`＋`wlan*` IPv4；試連、位址列舉、握手都可注入替身。`AdbPairingController._grant()` 把「連不上」分到新階段 `PairingPhase.connectFailed`，設定頁新增對應畫面。原神先做完，鳴潮逐檔平移。

**Tech Stack:** Flutter／Dart（`dart:io` `Socket`、`NetworkInterface`）、`flutter_adb` 1.0.0、Riverpod、gen-l10n。

**Spec:** `docs/superpowers/specs/2026-12-05-adb-connect-fallback-design.md`

## Global Constraints

- 不改 Kotlin、不改 method channel；配對（`pairWithCode`）維持 `127.0.0.1`。
- log 訊息英文、logger `capture.adb`／`capture.pairing`；不寫出 IP，只寫 `via=loopback` 或 `via=wifi`。
- TCP 試連逾時 1 秒；握手沿用 `_connectTimeout`（10 秒）；不開 `flutter_adb` 的 `verbose`。
- Wi‑Fi 位址只取介面名稱以 `wlan` 開頭、非 link-local 的 IPv4。
- `AdbConnector`、`AdbShellClient.connectAny` 介面不變。
- 新畫面不放「略過」；按鈕沿用既有 key：`actionOpenWirelessDebugging`、`setupRetry`、`setupUseManual`（配 `_useManual()`）。
- 新字串先寫 `app_zh.arb`，再翻其他有實際譯文的 ARB（兩個 repo 各 31 個）；用「裝置」不用「手機」；文中提到的按鈕名稱要等於該語系該 repo 的實際按鈕文字。
- 所有新宣告寫一行 `///` dartdoc；註解中文全形；commit 用 PowerShell（GPG）。
- 模擬器：不要用其他 session 占用中的裝置；安裝 debug 版前先查同套件既有版本，已裝較新版本（version code > 1）就先停下來問，避免 flutter 自動解除安裝清掉資料。

## Review Focus

- 有多個 `wlan*` 位址（例如 `wlan0` 加熱點 `wlan1`）：每個都要試，不能只試第一個。→ Task 1 測試 `tries every wifi address in order`。
- `NetworkInterface.list()` 拋例外：只試 loopback，不能讓整個連線失敗或丟出例外。→ Task 1 測試 `falls back to loopback only when listing interfaces throws`。
- 握手卡住逾時：要換下一個位址，不能把 `TimeoutException` 丟給呼叫端。→ Task 1 測試 `handshake timeout moves on to the next host`。
- `connectFailed` 時回到前景（`refresh()`）不能把階段改掉。→ Task 2 測試 `refresh keeps connectFailed`。
- 在 `connectFailed` 按「重試」後連上但授權失敗，要進 `grantFailed`，不能留在 `connectFailed`。→ Task 2 測試 `retry from connectFailed that connects but cannot grant → grantFailed`。

---

### Task 1：原神：連線 fallback 與 log

**Files:**
- Modify: `lib/services/android/flutter_adb_session.dart`
- Test: `test/services/android/flutter_adb_session_test.dart`

**Interfaces:**
- Produces（皆在 `flutter_adb_session.dart`，top-level）：
  - `enum TcpProbe { refused, timeout, ok }`
  - `Future<TcpProbe> probeTcp(String host, int port, {Duration timeout = const Duration(seconds: 1)})`：`Socket.connect` 成功立刻 `destroy()` 回 `ok`；`SocketException` 回 `refused`；逾時回 `timeout`。
  - `List<String> pickWifiIpv4(Iterable<NetworkInterface> interfaces)`：名稱 `wlan` 開頭、`InternetAddressType.IPv4`、非 `isLinkLocal` 的位址字串，保持原順序。
  - `Future<List<String>> wifiIpv4Addresses()`：`NetworkInterface.list(type: InternetAddressType.IPv4)` 交給 `pickWifiIpv4`；例外回 `[]`。
  - `@visibleForTesting Future<AdbSession?> connectViaHosts(int port, {required Future<List<String>> Function() wifiHosts, required Future<TcpProbe> Function(String host, int port) probe, required Future<AdbSession?> Function(String host, int port) handshake})`：依序試 `['127.0.0.1', ...wifiHosts()]`；每個位址照 spec 第 1 節流程；`handshake` 回 null、丟例外或逾時都換下一個；第一個 session 就回傳；全失敗回 null。
  - `connectFlutterAdb(crypto, port)` 簽名不變：`guardAdbZone(() => connectViaHosts(port, wifiHosts: wifiIpv4Addresses, probe: probeTcp, handshake: ...))`，`handshake` 用 `AdbConnection(host, port, crypto).connect().timeout(_connectTimeout)`，失敗時 `_disconnect`。
  - `guardAdbZone` 加 `ZoneSpecification(print: ...)`，把 print 內容記成 `adb library: <line>`（info）。

- [ ] **Step 1：寫失敗測試**（`group('connectViaHosts', ...)`，用假 `probe`／`handshake` 記錄呼叫，假 session 用測試檔既有的 session 替身或簡單 `implements AdbSession`）
  - `tries loopback first and stops when it connects`：probe 全 ok、handshake 在 `127.0.0.1` 成功 → handshake 只呼叫一次，host 為 `127.0.0.1`；log 有 `adb connected via=loopback port=5555`。
  - `refused loopback falls back to wifi`：wifiHosts `['192.168.8.200']`；`127.0.0.1` probe refused → handshake 只對 `192.168.8.200` 呼叫；log 依序含 `adb tcp probe via=loopback port=5555 result=refused`、`adb tcp probe via=wifi port=5555 result=ok`、`adb connected via=wifi port=5555`；所有 log 訊息都不含 `192.168.`。
  - `handshake failure on loopback falls back to wifi`：兩個 probe ok、loopback handshake 回 null → 改試 wifi；log 含 `adb handshake failed via=loopback port=5555`。
  - `handshake timeout moves on to the next host`：loopback handshake 丟 `TimeoutException` → 不丟出、改試 wifi。
  - `tries every wifi address in order`：wifiHosts `['192.168.8.200', '192.168.43.1']`，前兩個失敗 → 第三個（`192.168.43.1`）被試。
  - `falls back to loopback only when listing interfaces throws`：wifiHosts 丟例外 → 只試 `127.0.0.1`、全失敗回 null、不丟出。
  - `returns null when every host fails`。
- [ ] **Step 2：寫失敗測試** `pickWifiIpv4`：假 `NetworkInterface`（`implements NetworkInterface`，給 `name`／`addresses`）含 `wlan0` 的 `192.168.8.200`、`wlan0` 的 `169.254.1.2`、`rmnet0` 的 `10.1.2.3`、`tun0` 的 `10.8.0.2`、`wlan1` 的 `192.168.43.1` → 結果 `['192.168.8.200', '192.168.43.1']`。
- [ ] **Step 3：寫失敗測試** `probeTcp`：
  - 本機 `ServerSocket.bind(InternetAddress.loopbackIPv4, 0)` 的連接埠 → `ok`。
  - bind 後立刻關閉取得的連接埠 → `refused`。
- [ ] **Step 4：寫失敗測試** `guarded zone logs prints from flutter_adb`：`guardAdbZone(() async { print('Failed to connect to ADB: x'); return 1; })` → 回 1，log 有 `adb library: Failed to connect to ADB: x`。
- [ ] **Step 5：跑測試確認失敗**
  Run：`fvm flutter test test/services/android/flutter_adb_session_test.dart`
  Expected：編譯失敗（`connectViaHosts`、`pickWifiIpv4`、`probeTcp`、`TcpProbe` 未定義）。
- [ ] **Step 6：實作** Interfaces 列出的宣告；`_host` 改名為 `_loopback`（配對仍用它）。
- [ ] **Step 7：跑測試確認通過**
  Run：`fvm flutter test test/services/android/`
  Expected：All tests passed!
- [ ] **Step 8：Commit**
  `fix(android): fall back to the Wi-Fi address when adb loopback connect fails`

### Task 2：原神：配對流程分出 `connectFailed`

**Files:**
- Modify: `lib/state/adb_pairing.dart`
- Test: `test/state/adb_pairing_test.dart`

**Interfaces:**
- Consumes：無（`AdbShellClient.connectAny` 介面不變）。
- Produces：`PairingPhase.connectFailed`（放在 `grantFailed` 前，dartdoc：配對成功但連不上無線偵錯（所有連接埠、所有位址都失敗））。`retryGrant()` 簽名不變，`connectFailed` 也適用。

- [ ] **Step 1：寫失敗測試**（沿用 `_Ops.reachable`、`_Ops.grantWorks`）
  - `pairing code success but cannot connect → connectFailed`：`ops.reachable = false` → `connectFailed`；`capture.pairing` log 仍有 `grant: could not connect ports=...`。
  - `pairing code success but grant fails → grantFailed`：既有測試保留。
  - `refresh keeps connectFailed`：進 `connectFailed` 後呼叫 `refresh()` → 仍是 `connectFailed`。
  - `retry from connectFailed that connects → done`：`reachable=false` 進 `connectFailed`，改 `reachable=true` 後 `retryGrant()` → `done`。
  - `retry from connectFailed that connects but cannot grant → grantFailed`：同上但 `grantWorks=false` → `grantFailed`。
- [ ] **Step 2：跑測試確認失敗**
  Run：`fvm flutter test test/state/adb_pairing_test.dart`
  Expected：`connectFailed` 未定義而編譯失敗。
- [ ] **Step 3：實作**：`_grant()` 在 `connectAny` 回 false（含沒有連接埠）時記下「沒連上」，最後依「沒連上 → `connectFailed`；否則依 `hasWriteSecureSettings()` → `done`／`grantFailed`」；`refresh()` 的直接 return 清單加入 `connectFailed`。`AdbShellException`（連上後才會發生）維持歸 `grantFailed`。
- [ ] **Step 4：跑測試確認通過**
  Run：`fvm flutter test test/state/`
  Expected：All tests passed!（若 `log_access_setup_page.dart` 的 switch 因新列舉值編譯失敗，先在該處加 `PairingPhase.connectFailed => _grantFailed(l)` 暫代，Task 3 換掉）
- [ ] **Step 5：Commit**
  `fix(android): tell adb connect failures apart from grant failures during pairing`

### Task 3：原神：`connectFailed` 畫面與字串

**Files:**
- Modify: `lib/pages/log_access_setup_page.dart`
- Modify: `lib/l10n/app_*.arb`（31 個有實際譯文的檔案）
- Test: `test/pages/log_access_setup_page_test.dart`、`test/pages/phone_layout_pages_test.dart`

**Interfaces:**
- Consumes：Task 2 的 `PairingPhase.connectFailed`、`retryGrant()`。
- Produces：ARB key `setupConnectFailedTitle`、`setupConnectFailedBody`、`setupConnectFailedHowTitle`、`setupConnectFailedHowBody`（各附 `@` description，英文）。

繁中定稿（`app_zh.arb`）：

| key | 值 |
|---|---|
| `setupConnectFailedTitle` | `配對成功，但連不上無線偵錯` |
| `setupConnectFailedBody` | `本 App 已經和裝置配對，但連不上無線偵錯。部分裝置的系統會限制 App 在裝置上連線到無線偵錯。` |
| `setupConnectFailedHowTitle` | `可以試試` |
| `setupConnectFailedHowBody` | `1. 到「無線偵錯」頁把開關關掉再打開\n2. 回到本 App 按「重試」\n\n如果還是不行，這台裝置可能無法自動讀取，請改用手動輸入網址。` |

- [ ] **Step 1：寫失敗測試**（`log_access_setup_page_test.dart`，沿用 `_Ctl`、`_Platform`）
  - `connect failed offers wireless debugging, retry and manual entry`：階段 `connectFailed` → 顯示 `setupConnectFailedTitle`、`setupConnectFailedHowBody`；不顯示 `setupSkipGrant`；點 `actionOpenWirelessDebugging` → `_Platform` 記錄開啟無線偵錯（替身需補 `openWirelessDebugging` override）；點 `setupRetry` → `ctl.calls` 含 `retryGrant`；點 `setupUseManual` → `find.byType(LogAccessSetupPage)` 為 `findsNothing`，且 `find.text(l.manualUrlTitle)` 為 `findsOneWidget`（目前沒有既有測試可比照，這是新斷言）。
  - `phone_layout_pages_test.dart`：phase 清單加入 `PairingPhase.connectFailed`（直向、橫向都跑）。
- [ ] **Step 2：跑測試確認失敗**
  Run：`fvm flutter test test/pages/log_access_setup_page_test.dart test/pages/phone_layout_pages_test.dart`
  Expected：FAIL（key 未定義或畫面不符）。
- [ ] **Step 3：先加 `app_zh.arb` 四個 key**，再補其他 30 個有實際譯文的 ARB：從繁中翻；「無線偵錯」頁名、「重試」、「手動輸入網址」分別對齊該語系的 `actionOpenWirelessDebugging`／無線偵錯用語、`setupRetry`、`setupUseManual`。跑 `fvm flutter gen-l10n`。
- [ ] **Step 4：實作 `_connectFailed(AppLocalizations l)`**：照 `_grantFailed` 版面——第一張 `SectionCard`（title／body），第二張 `SectionCard`（HowTitle／HowBody＋`OutlinedButton`「前往無線偵錯」→ `platform.openWirelessDebugging`），之後 `FilledButton`「重試」→ `ctl.retryGrant`、`TextButton`「改用手動輸入網址」→ `_useManual`；build 的 switch 加 `PairingPhase.connectFailed => _connectFailed(l)`。
- [ ] **Step 5：跑測試確認通過**
  Run：`fvm flutter test test/pages/`
  Expected：All tests passed!
- [ ] **Step 6：全套檢查**
  Run：`fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test`
  Expected：`No issues found!`、`All tests passed!`
- [ ] **Step 7：Commit**
  `fix(android): show a dedicated screen when wireless debugging cannot be reached`

### Task 4：原神：模擬器實跑

- [ ] **Step 1**：挑一台沒被其他 session 占用的模擬器（`device_list`／agent-device 開得起來的）；`adb shell dumpsys package tw.reh.genshin.gacha` 查既有版本，version code > 1 就停下來問使用者。
- [ ] **Step 2**：`fvm flutter run` debug 版，走完整配對（開發人員選項、通知、無線偵錯配對碼）。
  Expected：配對完成進 `done`；log 有 `adb tcp probe via=loopback ... result=ok` 與 `adb connected via=loopback`。
- [ ] **Step 3**：確認 `wifiIpv4Addresses()` 在模擬器回傳至少一個位址（暫時 log 或 debugger 皆可，不留在程式碼）。模擬器沒有 `wlan*` 時記錄下來即可，不阻擋。
- [ ] **Step 4**：收尾：還原旋轉等狀態、關閉 flutter run；記錄結果到 ledger。

### Task 5：鳴潮：逐檔平移

**Files:**（鳴潮 repo `E:\IdeaProjects\wuthering-waves-convene-gacha-analyzer`）
- Modify：與 Task 1–3 相同的檔案與測試。

**Interfaces:**
- Consumes：Task 1–3 的最終程式碼與字串。

- [ ] **Step 1**：`flutter_adb_session.dart`、`adb_pairing.dart` 與對應測試：從原神複製，只換套件名稱（`genshin_impact_wish_gacha_analyzer` → `wuthering_waves_convene_gacha_analyzer`）；保留鳴潮既有差異（`keyName` 與其註解）。
- [ ] **Step 2**：`log_access_setup_page.dart`：只加 `_connectFailed` 與 switch 分支；`_useManual` 沿用鳴潮既有實作（開 `showManualCredentialDialog`）。測試同 Task 3，手動輸入對話框的斷言改成 `find.text(l.manualCredentialTitle)`。
- [ ] **Step 3**：ARB：四個 key 的值與原神逐字相同；只有「手動輸入網址」要等於鳴潮該語系的 `setupUseManual`，若與原神不同就照鳴潮。
- [ ] **Step 4**：驗證兩邊一致
  Run（在 `E:\IdeaProjects`）：
  `for k in setupConnectFailedTitle setupConnectFailedBody setupConnectFailedHowTitle setupConnectFailedHowBody; do diff <(cd genshin_impact_wish_gacha_analyzer; for f in lib/l10n/*.arb; do grep "\"$k\"" $f; done) <(cd wuthering-waves-convene-gacha-analyzer; for f in lib/l10n/*.arb; do grep "\"$k\"" $f; done) && echo "$k SAME"; done`
  Expected：四個 key 都 `SAME`，或差異只出現在 `setupUseManual` 本來就不同的語系。
- [ ] **Step 5**：`fvm flutter gen-l10n && fvm dart format lib/ test/ && fvm flutter analyze && fvm flutter test`
  Expected：`No issues found!`、`All tests passed!`
- [ ] **Step 6**：照 Task 4 在模擬器實跑鳴潮（套件 `tw.reh.wuwa.gacha`，同樣先查既有版本）。
- [ ] **Step 7**：Commit（訊息同 Task 1–3，可合併成一個 commit：`fix(android): fall back to the Wi-Fi address and show a dedicated screen when adb cannot connect`）。

### 收尾（不在執行範圍，由使用者決定）

- 兩版各發內測 rc（`project_internal_release_manual` 記憶：下一個是 rc.9），請 Honor 玩家更新後重試並回傳 log。
- 兩個 repo 各開 PR。
