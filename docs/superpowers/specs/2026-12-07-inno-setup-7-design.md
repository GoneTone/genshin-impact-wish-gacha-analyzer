# Windows 安裝程式升級至 Inno Setup 7 設計

> 日期：2026-12-07
> 範圍：鳴潮 `wuthering-waves-convene-gacha-analyzer` 與原神 `genshin_impact_wish_gacha_analyzer` 兩個 repo，改法相同；本文件兩邊各放一份，內容一致。
> 規模：小改動（簡版設計文件）。

## 目的

Windows 安裝檔改用 Inno Setup 7（目前穩定版 7.1.1，2026-10-28），同時採用 7 的新功能：

- 精靈與提示框跟著系統切換深淺色，和 App 預設的「跟隨系統」主題一致。
- 改用官方內建的繁中／簡中翻譯。7.0.2 起官方收錄的就是我們 repo 內那份翻譯（檔頭為 GoneTone），官方版另有 7.1.0 的全形句號調整，不必再自帶 `.isl`。
- 安裝程式本身改為 64 位元。App 只有 x64 版，32 位元 Windows 應在安裝一開始就被擋下，而不是裝完才跑不起來。

## 目標／非目標

- 目標：兩個專案的本機建置（`build_release.ps1`）與 CI（`release.yml`）都改用 Inno Setup 7.1.1 編譯，產出的安裝檔外觀為 `windows11 dynamic`。
- 非目標：不改安裝流程與 `[Code]` 區段的行為（鳴潮：WebView2 偵測與安裝、WinDivert 驅動卸載；原神：偵測並移除舊版 Electron 版；兩邊共有：刪除使用者資料提示、移除根憑證）、不處理安裝檔簽章（`build_release.ps1` 的簽章段維持 TODO）。精靈字型與尺寸直接沿用 7 的新預設（Segoe UI 9pt、`WizardSizePercent` 120%），不另外設定、不改回 6 的 Tahoma。
- 反目標：升級後若覆蓋安裝、程式內更新或解除安裝任何一條流程行為改變（例如 WinDivert 驅動沒卸載、`<AppId>_is1` 的 `InstallLocation` 讀不到、刪憑證的確認視窗看不到），就算編得過也是失敗。

## 做法比較

| 做法 | 說明 | 取捨 |
|---|---|---|
| **A. 全面改用 7.1.1（採用）** | `.iss` 用 7 的新指令、刪自帶 `.isl`；本機與 CI 都只認 Inno Setup 7 | 一次到位；代價是本機需另裝 7、CI 不能再用 Chocolatey |
| B. 只換編譯器，不用新功能 | 改用 7 編譯，但 `.iss` 不動 | 沒有深色模式和 64 位元，使用者明確要新功能，不符需求 |
| C. 6 與 7 都相容 | `.iss` 用 `#if Ver` 分支 | 多一層條件、要長期維護兩套，沒有實際需要 |

使用者選 A，並在實際截圖比較 `modern`／`windows11` 淺深色四種版本後選定 `windows11 dynamic`：主畫面和 `modern` 幾乎相同，但提示框是 Windows 11 原生樣式，深色時也會一起變深。

## 已決定的改動

### `scripts/build_installer/installer.iss`

- `ArchitecturesInstallIn64BitMode=x64compatible` → `SetupArchitecture=x64`。`ArchitecturesAllowed` 與 `ArchitecturesInstallIn64BitMode` 會預設為 `x64compatible`，32 位元 Windows 會被擋下，ARM64 仍可透過模擬安裝。
- `WizardStyle=modern` → `WizardStyle=windows11 dynamic`。
- `simpchinese`／`tradchinese` 的 `MessagesFile` 改為 `compiler:Languages\ChineseSimplified.isl`／`compiler:Languages\ChineseTraditional.isl`。
- `[Languages]` 新增 7 的兩個新官方語言 `icelandic`（`compiler:Languages\Icelandic.isl`）與 `lithuanian`（`compiler:Languages\Lithuanian.isl`），依字母序插入。語言清單的既有規則是「Inno Setup 官方語言全部列入」，與 App 支援哪些 locale 無關。
- 其餘不動。已核對 7 的不相容變更：`[Code]` 沒用到 `EnableFsRedirection`、`{sysnative}`、`WizardResizable`；`AppVerName` 已明確設定，不受新預設值影響；原神偵測舊版時明確指定 `HKLM32`／`HKLM64`／`HKCU`，64 位元安裝程式下仍讀得到兩種登錄檔檢視。

### 刪除檔案

- `scripts/build_installer/ChineseSimplified.isl`
- `scripts/build_installer/ChineseTraditional.isl`

### `scripts/build_installer/build_release.ps1`

- `Find-ISCC` 的登錄檔改找 `Inno Setup 7_is1`（HKLM、WOW6432Node、HKCU），預設路徑改為 `Inno Setup 7\ISCC.exe`（`Program Files` 與 `Program Files (x86)`）；PATH 備援保留。
- 找不到時的訊息改為 Inno Setup 7、需 7.1.1 以上；檔頭註解同步。

### `.github/workflows/release.yml`

- Chocolatey 的 `innosetup` 套件停在 6.7.1、沒有 7，改為從官方 GitHub release 下載 `innosetup-7.1.1-x64.exe`，比對 SHA256 `8A5A6711C3766A6E5FB74F280BA0E3551E719CE94538D901FDBD1F8F9920B3F0`，不符就讓 job 失敗；再以 `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART` 安裝到明確指定的 `/DIR`，並把該目錄加進 `GITHUB_PATH`。
- 「Verify ISCC on PATH」步驟保留，並印出 `ISCC --version`。

## 驗收

1. 本機用 7.1.1 跑 `build_release.ps1` 產出正式安裝檔，編譯無錯誤。
2. 實機依序跑完，兩個專案都要：
   - 覆蓋安裝：在目前用 Inno 6 編的已安裝版本上，以新安裝檔升級。鳴潮要確認 WinDivert 驅動卸載、檔案沒有被鎖住；原神要確認沒裝舊版 Electron 版時不會誤跳「偵測到舊版」提示。
   - 程式內更新：由舊版號建置以 App 內更新升級到新安裝檔（沿用程式內更新功能的實測法：暫改舊版號建置並安裝，再更新到新安裝檔），確認靜默安裝與重開正常。
   - 解除安裝：「是否刪除使用者資料」提示框與 `certutil` 刪憑證確認視窗都要看得到；深淺色各看一次。
   - 繁中、簡中、英文、冰島文、立陶宛文介面各開一次確認翻譯（後兩者只確認能正常顯示）。
3. CI 的下載與 SHA256 步驟在下一次走 `release.yml` 發版時驗證；本機無法模擬，風險列在 PR 描述。

## 實作時發現：自繪提示框截斷長路徑

實機驗收時發現，解除安裝的「是否刪除使用者資料」提示框在 Inno 7 自繪樣式（深色模式、`windows11` 樣式）下會截斷路徑，路徑之後的「此操作無法復原」警告整行消失。以試用安裝檔逐一比較後確認：

- 觸發條件是**無法換行且比提示框寬的字串**（路徑）；一般文字自動換行本身沒問題（原神舊版 Electron 偵測提示原文即正常顯示，不需修改）。
- 7.2.0-preview-1 仍有同樣問題；改用 `TaskDialogMsgBox` 也一樣被截斷，且無法設「否」為預設按鈕。

處置：`UninstallRemoveDataBody` 不再顯示展開後的完整路徑，改為兩個參數各占一行：`%1`＝資料夾名稱、`%2`＝`%APPDATA%\tw.reh\`，寫成「將永久刪除以下資料夾的所有內容：／資料夾名稱／（位於 %APPDATA%\tw.reh\ 內）」，警告文字維持在後面。資料夾名稱放前面，是因為 `tw.reh` 是兩個 App 共用的上層資料夾，單獨列在第一行容易被誤會成整個都會刪（最終審查指出）。`[Code]` 的 `MsgBox` 改傳這兩個字串（實際刪除用的 `UserDataDir` 不變）。這是本次唯一動到 `[Code]` 顯示邏輯的地方，只影響顯示文字。英文、繁中、簡中皆以截圖確認完整顯示。

## 留給實作者決定

- CI 安裝的目錄名稱與步驟名稱。
- `build_release.ps1` 是否在找到 ISCC 後印出 `ISCC --version`。
