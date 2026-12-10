# 更新日誌支援 HTML 顯示

## 意圖

App 內的更新日誌（「新版本」與「目前版本」對話框共用的 `ReleaseNotesContent`）目前用 markdown_widget 渲染 GitHub release body，遇到 HTML 標籤會原樣當文字顯示。v1.9.0 起的「下載 Download」段落已用到 `<a><img height="80"></a>` 徽章（Windows 徽章為 SVG）與 `<sub>` 商標聲明，在 App 內是壞的。

目標是**之後寫 release note 可以放心使用各種 HTML**，不需要每遇到新標籤就改程式。鳴潮與原神兩個專案的實作完全相同，兩邊同步處理。

## 目標／非目標

- 目標：release body 內的 HTML（含行內與區塊）照 GitHub 的意思渲染；徽章圖片（含 SVG）可顯示、可點開連結；`<sub>` 為小字；表格可顯示。
- 目標：Markdown 原有元素（標題、清單、連結、粗體、程式碼、引言、分隔線、`#N`／`@user` 精簡連結）顯示不退步，亮暗模式皆正常。
- 非目標：Android 版不隱藏 Play 徽章或 Windows 下載連結（照 GitHub 原樣顯示）。
- 反目標：圖片或表格撐破對話框寬度、產生水平溢出；連結點了沒反應。

## 做法（已選定方案 1）

考慮過的三種方案：

1. **Markdown → HTML，整段交給 `AppHtml`（選定）**：用 `markdown` 套件轉出 HTML，原生 HTML 原樣保留，交給 flutter_html 渲染。HTML 為一等公民、後續免改程式；代價是排版改由 flutter_html 負責，需重調樣式。
2. 保留 markdown_widget，自行把 HTML 片段對應成其節點：markdown 解析器把成對標籤拆成不相連片段，要自己縫回；只支援有寫對應的標籤，等於重造 HTML 渲染器，與目標相反。
3. 混合渲染（Markdown 段落用 markdown_widget、HTML 區塊用 `AppHtml`）：行內 HTML（段落中的 `<sub>`、`<br>`）仍會露出原始碼，且兩套排版引擎樣式易不一致。

選 1 的理由：唯一能真正「什麼 HTML 都能用」的方案，且沿用專案既有的 `markdown`、flutter_html、`AppHtml`。

## 設計

- `ReleaseNotesContent`：`linkifyGithubReferences(body)` → `markdownToHtml(..., extensionSet: ExtensionSet.gitHubWeb)`（只有 `gitHubWeb` 內含 `AlertBlockSyntax`，`> [!CAUTION]` 才會轉成提示框）→ `AppHtml`。
- 刪除 `releaseNotesMarkdownConfig`、`releaseNotesMarkdownGenerator`、`_ReleaseLinkNode`（workaround 對象消失）；若專案內已無其他 markdown_widget 使用處，移除該依賴並同步更新 `legacy_material_bridge.dart` 的註解。
- 新增依賴 `flutter_html_svg: ^3.0.0`、`flutter_html_table: ^3.0.0`（與 flutter_html 3.0.0 同系列）。兩個 extension 直接掛在 `AppHtml` 預設的 `extensions`，所有 `AppHtml` 使用處（含物品詳情）一併受惠，不另開參數。
- 樣式：透過 `AppHtml` 的 `style` 參數，以主題 token 調整標題、清單、引言／提示框、程式碼、表格框線、`sub`，對齊現有對話框視覺與亮暗模式。
- 圖片與表格寬度不得超出卡片寬度（窄視窗與手機直向時同樣成立）。
- log：Markdown 轉換失敗時以 `Logger` 記 warning（英文、帶 tag 與 body 長度），並退回以純文字顯示 body，對話框不可因此空白。

## 驗收

- 以 v1.11.0 實際 body 為 fixture 的 widget test：無 `<a`、`<img`、`<sub` 原始碼字樣外露；`#N`、`@user in` 精簡連結與空白仍正確（取代現有 markdown_widget 空白測試）；含表格與提示框的內容可渲染。
- 兩個專案皆 `fvm dart format`、`fvm flutter analyze`、`fvm flutter test` 全綠。
- 實際檢視：Windows 視窗（寬／窄）與 Android 模擬器（直向／橫向）、亮／暗模式下打開「目前版本」對話框，徽章（含 SVG）正常顯示、可點開，無溢出。

## 留給實作者

- 各標籤的具體樣式數值（間距、字級、框線色），以現有 theme token 為準。
- 圖片點擊在 `<a>` 內的行為若 flutter_html 預設不觸發 `onLinkTap`，由實作者補上使其可點。
