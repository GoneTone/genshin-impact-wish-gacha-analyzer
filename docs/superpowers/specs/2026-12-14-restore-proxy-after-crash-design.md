# 擷取中途當掉後還原使用者原本的代理設定

## 為什麼要做

電腦版擷取卡池網址時，會把系統代理（`HKCU\...\Internet Settings` 的 `ProxyEnable`、`ProxyServer`）改成 `127.0.0.1:18080`。正常結束時，`SysProxyGuard` 會把原設定原樣寫回去。但原設定只放在記憶體裡，如果擷取中途程式當掉或被強制關閉，下次啟動時 `cleanup_stale` 只能把代理關掉、刪掉 `ProxyServer`。結果用 Clash、v2rayN 或公司代理的人，原本的設定會被清掉。

另一款遊戲的卡池分析專案之後會參考這份改動，所以兩邊的行為要一致。

## 目標與非目標

- 目標：當掉後下次啟動，把代理還原成擷取前的設定，不再一律關掉。
- 非目標：偵測 PAC（`AutoConfigURL`）並提示使用者；擷取期間轉接使用者原本的代理。兩者都先不做。
- 不能出現的情況：使用者在當掉後自己改過的代理設定，被我們用舊備份蓋掉。

## 做法比較

1. **把原設定備份成檔案（採用）**：`apply()` 時寫檔，正常結束刪檔，啟動時發現有檔就照檔案還原。改動集中在 `rust/src/sys_proxy.rs`，Dart 端與 FRB 介面都不用動。
2. **備份寫進 registry 的自訂值**：同樣能還原，但會在 Windows 的系統設定機碼裡留下我們自己的值，解除安裝時也不好清。不採用。
3. **維持現狀**：使用者的代理設定會被清掉，等於沒有還原。不採用。

## 規則

- **檔案位置**：`%APPDATA%\genshin_impact_wish_gacha_analyzer\proxy_backup.txt`，跟 `ca\` 放在同一層。這個資料夾是 Rust 端自己管的，跟 Flutter 的 `tw.reh\...` 資料夾分開。解除安裝程式（`installer.iss` 的 `RemoveCaArtifacts`）要多刪這個檔案，否則 `RemoveDir` 會因為資料夾非空而失敗。
- **檔案格式**：純文字，不為此加 serde 依賴。第一行 `enable=<數字>`，第二行 `server=<值>`。`server` 是 `None` 時不寫第二行，用來區分「沒有值」和「空字串」。`enable=0` 但 `server` 有值，是 Clash 關閉後常見的狀態，也要原樣保留。
- **寫入順序**：`apply()` 先寫備份檔，再改 registry。順序反過來的話，中間當掉就救不回來。備份檔寫入失敗時記 warning，但仍繼續擷取；當掉時就退回現在的「關閉代理」行為。
- **不要把自己存成原設定**：`apply()` 讀到的現況如果已經指向 `127.0.0.1:18080`（上次殘留，而且啟動清理又失敗），不能把它存成原設定。這時有舊備份檔就沿用，沒有就當作「關閉、沒有 server」。
- **`cleanup_stale` 的判斷**（只有 registry 仍指向我們時才動 registry）：

  | registry 仍指向我們 | 有備份檔 | 動作 |
  |---|---|---|
  | 是 | 是 | 照備份還原，刪檔 |
  | 否 | 是 | 不動 registry（使用者或 Clash 已改過，保留較新的設定），只刪檔 |
  | 是 | 否 | 維持現在的關閉行為（舊版當掉、升級上來的情況） |
  | 否 | 否 | 不動作 |

  回傳值維持 `bool`（有沒有動到 registry），FRB 簽名不變，不用重跑 codegen。
- **正常結束**：`SysProxyGuard` drop 時還原成功才刪備份檔，還原失敗就留著，讓下次啟動處理。
- **取消逾時**：`gacha_repository.dart` 在取消逾時時會呼叫 `cleanup_stale`，那時 session 可能還沒結束。如果清理先跑，會照備份還原並刪檔，之後 guard drop 再寫一次相同的值，刪檔時檔案已不存在也視為成功。如果 guard 先 drop，清理就不會動作。兩種順序結果一樣。
- **log**：新增的訊息用英文，不把代理位址原樣寫進 log。啟動清理比 `startLogStream` 早執行，Rust 端的 tracing 在那時還送不到 Dart log，所以只靠 Dart 端既有的 `cleanup_stale_proxy` 訊息。

## 驗證

- 把「registry 現況＋備份檔內容＋目標位址 → 要做什麼」抽成純函式，用 Rust 單元測試涵蓋上表四種情況。備份檔讀寫的 helper 接受路徑參數，測試用 `tempfile` 建立暫存資料夾，不要改 `APPDATA` 環境變數，也不碰真實 registry。
- 在 `rust/` 跑 `cargo test`，另外跑 `fvm flutter analyze`、`fvm flutter test`。
- 實際當掉一次（這會改到這台電腦的系統代理，要先取得同意才做）：
  1. 記下目前的代理設定。
  2. 設成假代理 `127.0.0.1:7890`。
  3. 開始擷取後，從工作管理員強制結束 App。
  4. 重開 App，確認 registry 回到 `127.0.0.1:7890`、備份檔已刪除。
  5. 把代理還原成第 1 步記下的設定。
