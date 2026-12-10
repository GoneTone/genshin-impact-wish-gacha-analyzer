/// GitHub release v1.9.0 的實際 body（Markdown 夾雜 HTML 徽章、`<sub>`、
/// `> [!CAUTION]` 提示框），供更新日誌渲染測試當 fixture。
const String releaseBodyV190 = r'''
## 此版本重點

在 Android 上設定無線偵錯一直卡關？這版幫你把路鋪平了 📱 配對時沒連 Wi‑Fi 會直接告訴你原因，從通知欄打開 Wi‑Fi 後也會自動繼續；三星裝置被「自動封鎖程式」擋住時，會告訴你去哪裡關掉；「配對成功，但還差一步」的說明也重寫了，不會再讓人誤以為要去開「USB 偵錯」。

連線也更耐操了 🔌 有些裝置會擋住 App 從本機連到無線偵錯，現在會自動改用裝置的 Wi‑Fi 位址再試一次；真的連不上，也會顯示專屬的說明畫面，不再叫你去開不相干的開關。另外也修正了解除配對要等半分鐘才跳出結果的問題。

除此之外，我們還做了：
- Android：成功更新祈願紀錄幾次後，會邀請你到 Google Play 評分；設定頁「關於」也多了「到 Google Play 評分」按鈕（用得順手的話，拜託給個五星）
- 修正了開啟「遮蔽介面中的 UID」後，匯入、匯出視窗仍顯示完整 UID 的問題
- 匯出檔與雲端同步的資料瘦身約 42%（流量跟硬碟都鬆了一口氣）
- 團隊改名為「米遊宇宙共研社 MiYouverse Lab」：關於頁 Banner 與社群連結都換上新面孔
- 底層升級到 Flutter 3.50.1
- 多輪 Crowdin 翻譯更新
- 出金率沒有提升，但配對成功率有 📈

## What's New

Stuck setting up wireless debugging on Android? This update paves the road for you 📱 If you're not on Wi‑Fi, the pairing step now tells you why — and picks up automatically once you turn Wi‑Fi on from the notification shade. On Samsung devices blocked by Auto Blocker, it shows you where to turn it off, and the "Paired, one more step" instructions have been rewritten so nobody goes hunting for "USB debugging" anymore.

Connections are tougher too 🔌 Some devices block apps from reaching wireless debugging locally, so the app now retries through your device's Wi‑Fi address. If it still can't connect, you get a dedicated help screen instead of being sent to toggle an unrelated switch. We also fixed unpairing taking half a minute to show its result.

On top of that, we also did:
- Android: after a few successful wish history updates, you'll be invited to rate the app on Google Play, and Settings → About now has a "Rate on Google Play" button (five stars if it treats you well, please)
- Fixed import and export dialogs showing full UIDs even with "Mask UID in interface" turned on
- Export files and cloud sync data are about 42% smaller (your bandwidth and disk can breathe again)
- Our team is now 米遊宇宙共研社 MiYouverse Lab — the About page banner and community links got a fresh look
- Under the hood: upgraded to Flutter 3.50.1
- Several rounds of Crowdin translation updates
- Your 5★ rate didn't go up, but your pairing success rate did 📈

---

## What's Changed
* fix(privacy): mask UIDs in import and export dialogs by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/178
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/179
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/180
* chore: rename team to MiYouverse Lab by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/185
* chore(deps): bump pub, cargo and actions dependencies by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/186
* chore(flutter): upgrade to Flutter 3.50.1 and migrate to material_ui by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/187
* chore(deps): upgrade window_manager to 0.7.2 and screen_retriever to 0.4.2 by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/188
* feat(review): ask for a Google Play review after successful updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/189
* perf(export): write accounts JSON without indentation by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/191
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/190
* feat(android): show a Samsung Auto Blocker hint when wireless debugging is blocked by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/192
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/193
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/194
* feat(android): block the pairing step when the device is not on Wi-Fi by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/195
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/196
* fix(android): detect Wi-Fi connecting while the no-Wi-Fi hint is shown by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/197
* fix(l10n): clarify grant-failed hint so players stop enabling USB debugging by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/198
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/199
* fix(android): fall back to the Wi-Fi address and tell adb connect failures apart from grant failures by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/200
* fix(android): stop waiting on the dead adb stream when unpairing by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/202
* New Crowdin updates by @GoneTone in https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/pull/201


**Full Changelog**: https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/compare/v1.8.0...v1.9.0

---

## 下載 Download

<a href="https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/releases/download/v1.9.0/Genshin_Impact_Wish_Gacha_Analyzer-Setup-1.9.0.exe"><img src="https://raw.githubusercontent.com/GoneTone/genshin-impact-wish-gacha-analyzer/master/docs/images/en/download-windows.svg" alt="Download for Windows" height="80"></a> <a href="https://play.google.com/store/apps/details?id=tw.reh.genshin.gacha"><img src="https://play.google.com/intl/en_us/badges/static/images/badges/en_badge_web_generic.png" alt="Get it on Google Play" height="80"></a>

> [!CAUTION]
> Google Play 版需要經過商店審核，通常會比這裡晚幾小時到幾天才更新到這個版本；商店還沒出現新版本時請稍後再查看。
>
> The Google Play version must pass store review, so it usually updates to this version a few hours to a few days later than this page. If the store doesn't show the new version yet, please check back later.

<sub>Google Play 和 Google Play 標誌是 Google LLC 的商標。Google Play and the Google Play logo are trademarks of Google LLC.</sub>

## 貢獻翻譯 Contribute Translation
請協助我們將軟體翻譯成各國語言！

Please help us translate this software!

<https://crowdin.com/project/genshin-impact-wish-gacha-analyzer>

## 支援其他遊戲的版本 Versions for Other Games

- 鳴潮 Wuthering Waves：<https://github.com/GoneTone/wuthering-waves-convene-gacha-analyzer>
- 未來可能新增支援更多遊戲... More games may be supported in the future...

## 注意 Notice
**_Windows 版在安裝或執行時有可能會被防毒軟體阻擋，如果無法正常執行，請嘗試關閉防毒軟體後再執行看看，本軟體保證無毒。_**

**_The Windows version may be blocked by antivirus programs during installation or execution. If it cannot run normally, please try disabling your antivirus software before running it again. This software is guaranteed to be virus-free._**
''';
