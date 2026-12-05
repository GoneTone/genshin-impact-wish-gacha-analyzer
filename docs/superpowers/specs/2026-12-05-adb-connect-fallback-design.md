# 無線偵錯連不上：分開畫面、補 log、改連 Wi‑Fi IP 設計

## 為什麼

Honor X9c（`BRP-N21`，系統 `10.0.0.175(C636E6R4P1)`，馬來西亞版）的玩家回報：照提示開了「USB 偵錯」還是卡在「配對成功，但還差一步」。玩家匯出的 log 顯示：

- 配對每次都成功（`pairing ok=true`），系統「已配對的設備」清單裡也有本 App 的金鑰（`genshin-wish-analyzer`）。
- 但之後連線到無線偵錯的 connect 連接埠時，每次都失敗（`adb connect refused port=...`），`pm grant` 從來沒有執行到。每次更新也停在 `adbConnectFailed`。
- 玩家截圖顯示無線偵錯掛在 Wi‑Fi IP（`192.168.8.200:43337`）；App 一律連 `127.0.0.1`。

這揭露了三個問題：

1. **畫面給錯提示。**`AdbPairingController._grant()` 不論是「連不上」還是「連上但 `pm grant` 被擋」，都進 `PairingPhase.grantFailed`，畫面叫玩家去開安全性開關。連不上時開什麼開關都沒用。
2. **log 分不出原因。**`flutter_adb` 的 `AdbConnection.connect()` 把 TCP 連線失敗、TLS 握手失敗、裝置斷線全部吞掉回 `false`（錯誤只用 `print` 印到 stdout），我們只記得到 `refused`。
3. **可能是系統擋掉本機 loopback 連線。**Honor 修過 ADB 權限繞過漏洞（CVE-2025-57840，修正版本 MagicOS 10.0.0.1）；Google 也在討論限制裝置上的 App 經 loopback 連 adb。尚未證實，但改連 Wi‑Fi IP 是低成本、可驗證的嘗試。

原神與鳴潮用同一套無線偵錯流程，兩版一起改，內容逐字一致（只換套件名稱與術語）。

## 目標／非目標／反目標

- 目標：連不上時顯示「連不上」的說明，不再叫玩家去開安全性開關。
- 目標：log 能分辨 TCP 被拒、TCP 逾時、TCP 通但握手失敗，並記下是經哪個位址連上或失敗。
- 目標：`127.0.0.1` 連不上時改連裝置 Wi‑Fi IPv4 再試；配對、每次更新、解除配對都適用。
- 非目標：更新畫面 `adbConnectFailed` 的文案（「連不上無線偵錯。可能是配對已失效，請重新配對。」）與「重新配對」按鈕維持不變。配對真的失效時這段是對的；Honor 若靠 Wi‑Fi IP 連得上就不會再看到。
- 非目標：記住上次成功的位址、優先順序學習。每次都先試 `127.0.0.1` 再試 Wi‑Fi IP，多一次失敗只多幾百毫秒。
- 非目標：改 Kotlin 或 method channel 介面。
- 反目標：log 不能寫出完整 LAN IP（只記 `via=loopback` 或 `via=wifi`）；不能讓 Wi‑Fi IP 的重試把「連不上」的等待時間拉長到玩家以為卡死（每個連接埠只多試 Wi‑Fi 介面的位址，TCP 試連 1 秒，見設計第 1 節）。

## 方案

| 方案 | 取捨 |
|---|---|
| **A. Wi‑Fi IP 由 Dart `NetworkInterface.list()` 取得（採用）** | 不動 Kotlin 與 channel；NSD 在 Kotlin 端本來就只收 `host` 是本機位址的結果，拿到的會是同一個 IP |
| B. Kotlin NSD 一併回傳解析到的 host | 位址是 adbd 自己公告的，最準；但要改 channel 回傳型別與 Kotlin，依 CLAUDE.md 要用 release 版實跑驗證，成本較高 |
| C. 不做 fallback，只補 log 與分開畫面 | 最省事，但要再等一輪玩家回報才能動手，Honor 玩家這段期間一直不能用 |

連線失敗原因的分類：

| 方案 | 取捨 |
|---|---|
| **A. 連線前先用 `Socket.connect` 試連 1 秒（採用），再交給 `flutter_adb`；並在 `guardAdbZone` 攔 `print` 寫進 log** | 不改套件；能分出 refused／timeout／ok；`flutter_adb` 印出的錯誤訊息也留得下來 |
| B. fork `flutter_adb` 讓 `connect()` 拋出原因 | 最乾淨，但要維護 fork |

## 設計

### 1. 連線 fallback（`lib/services/android/flutter_adb_session.dart`）

- `connectFlutterAdb(crypto, port)` 改成依序嘗試多個位址：先 `127.0.0.1`，再裝置 Wi‑Fi 介面的 IPv4 位址（`NetworkInterface.list(type: InternetAddressType.IPv4)`，只取介面名稱以 `wlan` 開頭、非 link-local 的位址）。第一個成功就回傳 session。
  - 只取 `wlan*`（我的決定）：無線偵錯本來就只在 Wi‑Fi 上運作；行動網路（`rmnet*`）、VPN（`tun*`）等位址遇到丟封包會各等滿 1 秒，徒增等待。一般裝置只有一個 Wi‑Fi 位址，所以每個連接埠最多試 2 個位址。
- 取位址失敗（例外或空清單）就只試 `127.0.0.1`，行為與現在相同。
- 每個位址的嘗試流程：
  1. TCP 試連（`Socket.connect`，逾時 1 秒），立即關閉。結果分類：`refused`（`SocketException`，含連線被拒）、`timeout`、`ok`。
  2. `refused`／`timeout` 就換下一個位址，不再交給 `flutter_adb`。
  3. `ok` 才建立 `AdbConnection(host, port, crypto)` 做 `connect()`（沿用 `_connectTimeout` 10 秒）。
  4. `connect()` 回 `false` 或逾時（握手失敗）也換下一個位址（我的決定）：系統若是在 TLS／認證這一層擋 loopback（TCP 照收、之後才拒絕），只有繼續試 Wi‑Fi IP 才可能連上。握手被拒時裝置會立刻斷線，實際只多幾百毫秒；只有握手卡住才會等滿 10 秒，這種情況原本就會等。
- `AdbShellClient`、`AdbConnector` 型別、`connectAny` 的介面都不變；呼叫端（配對授權、resolver、解除配對）自動受惠。
- 配對（`pairWithCode`）不改，維持 `127.0.0.1`（已證實可配對）。

### 2. log（logger `capture.adb`，訊息英文）

- 每個位址嘗試後記一筆：`adb tcp probe via=<loopback|wifi> port=<n> result=<refused|timeout|ok>`。
- TCP `ok` 但 `connect()` 回 `false`：`adb handshake failed via=<...> port=<n>`。
- 連上：`adb connected via=<...> port=<n>`。
- `guardAdbZone` 加上 `ZoneSpecification(print: ...)`，把 `flutter_adb` 用 `print` 印出的訊息改寫進 log（`adb library: <訊息>`，info 等級）。這只是保險：不開 `verbose` 時套件唯一會印的是 `Failed to connect to ADB: $e`（多半是 TCP 失敗，試連已經涵蓋）。
- 不開 `verbose`（我的決定）：TLS 失敗的詳細原因只在 `verbose` 時才印，但 `verbose` 是整條連線的設定，連上後讀 logcat 時每個封包都會被格式化成字串印出，效能代價太大，內容也可能含敏感資料。握手失敗只記分類（`adb handshake failed`），已足以分辨「TCP 通但被拒」與「TCP 不通」。
- 不記錄 IP 位址本身。
- `AdbShellClient.connectAny` 既有的 `adb connect refused port=` 保留（代表該連接埠所有位址都失敗）。

### 3. 配對流程分開「連不上」（`lib/state/adb_pairing.dart`、`lib/pages/log_access_setup_page.dart`）

- `PairingPhase` 新增 `connectFailed`：配對成功但所有連接埠、所有位址都連不上。
- `_grant()`：
  - `connectAny` 失敗（或沒找到連接埠）→ `connectFailed`。
  - 連上後 `pm grant` 仍拿不到權限 → `grantFailed`（維持現狀）。
  - 例外 `AdbShellException`：連上後才可能發生，歸 `grantFailed`。
- `refresh()` 遇到 `connectFailed` 和 `grantFailed` 一樣直接 return。
- `retryGrant()` 在 `connectFailed` 也能用（重跑 `_grant()`，結果再分流）。
- 從設定頁「重試授權」進入（`startAtGrant`）維持先顯示 `grantFailed`。
- 新畫面 `_connectFailed`，樣式照 `_grantFailed`（兩張 `SectionCard`＋按鈕）：

  ```
  配對成功，但連不上無線偵錯

  本 App 已經和裝置配對，但連不上無線偵錯。部分裝置的系統會限制 App 在裝置上連線到無線偵錯。

  可以試試：
  1. 到「無線偵錯」頁把開關關掉再打開
  2. 回到本 App 按「重試」

  如果還是不行，這台裝置可能無法自動讀取，請改用手動輸入網址。

  ［前往無線偵錯］
  ［重試］
  ［改用手動輸入網址］
  ```

  - 「前往無線偵錯」：`platform.openWirelessDebugging`。
  - 「重試」：`ctl.retryGrant`，沿用 `setupRetry`。
  - 「改用手動輸入網址」：沿用設定頁說明頁既有的按鈕（`setupUseManual` 字串＋`_useManual()`：關閉設定頁並打開手動輸入視窗），不改變配對狀態。使用者選定，取代原草稿的「離開」按鈕；要單純離開用左上角返回鍵。
  - 不放「略過」：改成手動開關後，每次更新一樣要連得上，略過沒有幫助。
- 鳴潮版沿用鳴潮自己的 `setupUseManual` 與 `_useManual()`（打開的是鳴潮的手動輸入視窗），文案中「手動輸入網址」照鳴潮 `setupUseManual` 的實際文字。

### 4. 字串（ARB）

- 新增 key（暫定）：`setupConnectFailedTitle`、`setupConnectFailedBody`、`setupConnectFailedHowBody`。按鈕「前往無線偵錯」「重試」「改用手動輸入網址」沿用既有 key。
- 先寫繁中，再以繁中為基準翻其他語系；只加在有實際譯文的 ARB（兩個 repo 各 31 個），空殼不動。
- 用詞說「裝置」不說「手機」；文中引用的按鈕名稱要跟各語系實際按鈕文字一致。
- 兩個 repo 的新 key 逐字一致（術語差異除外）。

### 5. 實作後補的修正

- 連線時每換一個位址前都檢查取消；更新流程被取消後，不會再去試 Wi‑Fi IP。
- 握手逾時或丟例外只記一筆 `adb handshake error`，不再多記一筆 `adb handshake failed`。
- 「連不上」畫面按「重試」時，玩家可能剛把無線偵錯關掉再打開，NSD 會先回報舊連接埠，所以改用和更新流程相同的重試：連不上就等 NSD 回報新的連接埠再試。剛配對完的第一次連線不重試，免得真的連不上的裝置多等幾秒。
- 「連不上」畫面按「改用手動輸入網址」時，會刪掉本 App 的配對金鑰。之後更新會直接顯示「尚未設定自動讀取」和手動輸入，不會每次打開無線偵錯空等再失敗。裝置「已配對的裝置」清單裡的舊紀錄留著，連不上也收不回。
- 更新時連不上的既有說明 `logUnavailableAdbFailed` 原本只叫玩家重新配對，後面改接上「連不上」畫面最後那句（如果還是不行，請改用手動輸入網址）。這是改既有原文，下一個 Crowdin l10n PR 要檢查譯文有沒有被蓋回，被蓋回才用 `-b master` 補傳。cs、pl、ro 三個語系兩版原句原本不同，這次以原神版對齊。

## 測試與驗收

- 單元測試：
  - `connectFlutterAdb` 的位址順序與 fallback（`127.0.0.1` refused → Wi‑Fi IP 連上；取位址失敗只試 loopback）。位址列舉與 TCP 試連要能注入替身。
  - TCP 試連分類：refused、timeout、ok。
  - `guardAdbZone` 攔到 `print` 時寫進 log。
  - `_grant()` 分流：連不上 → `connectFailed`；連上但沒權限 → `grantFailed`。
- Widget 測試：`connectFailed` 頁顯示三個按鈕且各自呼叫正確動作；`phone_layout_pages_test` 加入 `connectFailed` 階段（直向、橫向）。
- 實跑：模擬器 debug 版走一次配對（`127.0.0.1` 可連的一般情況）確認沒有退化，log 出現 `via=loopback`；兩版都跑。同時確認 `NetworkInterface.list()` 在 Android 11 以上能列出 `wlan*` 位址（列不出來 fallback 就沒有作用）。
- Wi‑Fi IP 路徑實跑：在可 root 的模擬器用 iptables 擋掉 App 連 `127.0.0.1` 的高位連接埠（模擬系統擋 loopback），從「連不上」畫面按「重試」，log 要依序出現 loopback 試連失敗、`adb connected via=wifi`，並成功授權。adbd 要回到一般身分（`adb unroot`）再測，否則身分檢查會因為 uid 0 失敗。

## 留給實作的部分

- 新 key 的最終命名、各語系譯文。
- TCP 試連與位址列舉的注入方式（函式參數或 provider）。
