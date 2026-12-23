# Release SOP

如何發原神祈願卡池分析（Genshin Impact Wish Gacha Analyzer）新版本：Windows 安裝檔發到 GitHub Release，Android AAB 上傳到 Google Play。

## 前置條件

- `master` 已是要發版的 commit
- Tag 名遵循 semver：`vX.Y.Z` 或 `vX.Y.Z-rc.N`
- 你有 repo 的 release 建立權限

## 步驟

1. **觸發 release workflow**
   - GitHub repo → Actions → `release` → **"Run workflow"**
   - **tag**：`vX.Y.Z`（必須符合 semver；不要帶 `+build` 部分；prerelease 寫 `vX.Y.Z-rc.N`）
   - **prerelease**：要發 prerelease 才勾選
   - **github_notes**、**play_notes_en**、**play_notes_zh**：選填的更新內容，在網頁上執行時留空（單行欄位，貼多行內容會失去換行）
   - 點 **"Run workflow"**（CI 固定以 `master` 為發版基準）
   - 要連更新內容一起填，改用 `gh` 帶檔案執行（發 prerelease 加上 `-f prerelease=true`）：

     ```
     gh workflow run release.yml -f "tag=vX.Y.Z" -F "github_notes=@github.md" -F "play_notes_en=@play-en.txt" -F "play_notes_zh=@play-zh.txt"
     ```

     GitHub 的內容會放在草稿最上方，Google Play 的內容隨內部測試版本上傳。Play 的英文與繁中要一起給，各不超過 500 字元，超過時在建置前就會失敗。

2. **等 CI 跑完**
   - 觸發 workflow：`release`，先跑 `prepare`（驗證 tag、算版本號），再同時跑 `build-windows`（安裝檔）與 `build-android`（AAB），**兩邊都成功**才跑 `publish`（推版本號 commit 到 master、建 GitHub Release 草稿、AAB 上傳到 Play 內部測試軌道並推出）
   - Actions 頁面看 run 結果（run name = release tag）
   - Android 的後續步驟（升級正式版、確認「新功能」，沒帶更新內容時手動填寫）見本機 `private/play-store/README.md`

3. **確認 installer 已附上**
   - CI 成功後會自動建立一個 **草稿** release（標題 = tag），到該草稿頁面確認
   - Assets 區應該有 `Genshin_Impact_Wish_Gacha_Analyzer-Setup-X.Y.Z.exe`
   - Release notes = `github_notes` 的版本說明（有給才有）＋ 自動產生的 What's Changed ＋ 固定附帶的下載徽章／翻譯邀請／防毒說明（維護於 `.github/release-footer.md`；其中 `{{INSTALLER_URL}}` 由 workflow 換成這個版本安裝檔的直接下載網址，Publish 後才有效），Publish 前可自行編輯
   - Workflow run 的 step summary 會顯示 SHA-256 / size / release commit

4. **Publish**
   - 草稿頁面點 **"Publish release"**
   - GitHub 把 tag 打在 master 當下 tip（含 CI push 的 pubspec bump commit）

## 失敗排查

| 症狀 | 處理 |
|---|---|
| Workflow fail：tag 名不符 | 用正確 tag 重新 Run workflow（若已建草稿先刪草稿） |
| Workflow fail：Play 更新內容超過 500 字元，或只給一種語言 | 修改內容後重新執行 |
| Workflow fail：build / ISCC 失敗 | 看 step log；修代碼 push 到 master 後重新 Run workflow |
| Workflow 成功但 release 沒 exe | 從 workflow run 下載 artifact (`windows-installer-X.Y.Z+N`)，手動拖到草稿 |
| `build-windows` 或 `build-android` 失敗 | `publish` 不會執行，master、GitHub、Play 都沒有變動。不用改程式碼就能修好時（例如 secrets），在該 run 頁面按 **"Re-run failed jobs"**，只重跑失敗的建置，成功後 `publish` 會接著跑；要改程式碼時，修好推上 master 後用同一個 tag 重新 Run workflow |
| `publish` 推送 master 失敗 | 建置期間 master 被推了別的 commit；用同一個 tag 重新 Run workflow |
| `publish` 在上傳 Play 時失敗 | 版本號 commit 與草稿可能已建好；修好後按 **"Re-run failed jobs"** 重跑 `publish`，會沿用已推的版本號 commit 與草稿。**Play 已經收到該版本時不能再用同一個 tag**（版本代碼重複），要換下一個 rc 編號 |

## 注意事項

- **每次發版 CI 會自動 push 一個 pubspec bump commit 到 master**（兩個平台都建置成功後才推），commit author 顯示為 `github-actions[bot]`。
- **發版前不要手動改 pubspec version**——讓 CI 改，避免雙方衝突。
- **草稿不會建立 tag**：草稿狀態下 GitHub 不建 git tag，刪草稿即可重來；只有按 Publish 才會把 tag 打在草稿釘住的 commit 上。
- **發版固定以 master 為基準**：workflow 寫死 `ref: master` 並把 pubspec bump push 回 master，無法從其他 branch 發版；發版前確認 master tip 就是要發的 commit。
- **升 Flutter 版本走 PR 改 `.fvmrc`**：CI 與本地會同步切換。
