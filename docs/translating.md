# Translating

English | [繁體中文](#翻譯說明)

Want to correct a translation, or see the app in your own language? You can do it all on the GitHub website. There is nothing to install, and you do not need to know how to code. You only need a free GitHub account.

Just want to report a mistranslation? [Open an issue](https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/issues/new) and tell us the language, the current text and what it should say. We will change it for you.

## Before you start

- **Use Traditional Chinese as your first reference, then English.** The app is written in Traditional Chinese. If you do not read Chinese, translate from English.
- **Use the official in-game names** for pools, item types and other game terms. The [glossary](術語表.md) lists them for each language (its explanations are in Chinese). If the game is not available in your language, keep the English names.
- **Match the tone and punctuation** of the other texts in the same language.

## Where the texts are

All texts in the app are in the [`lib/l10n`](../lib/l10n) folder, with one file per language:

| Language | File |
|---|---|
| Traditional Chinese (original) | [`app_zh.arb`](../lib/l10n/app_zh.arb) |
| English | [`app_en.arb`](../lib/l10n/app_en.arb) |
| Other languages | `app_` + language code, for example [`app_ja.arb`](../lib/l10n/app_ja.arb) for Japanese |

Each line is one text. The name is on the left, and the text shown in the app is on the right. **Only translate the right side.** For example, in the English and German files:

```
"contributorsTitle": "Contributors",
"contributorsTitle": "Mitwirkende",
```

Not sure where a text appears? Search for its name in the Traditional Chinese or English file. Some texts have a `description` below them that explains where they are used.

## Correct a translation

1. Sign in to GitHub and open the file of your language in [`lib/l10n`](../lib/l10n).
2. Press the pencil icon at the top right of the file content. The first time, GitHub asks you to make your own copy: press **Fork this repository**.
3. Change the text, then press **Commit changes...** and **Propose changes**.
4. Write briefly what you changed, then press **Create pull request**. If you do not see a place to write, press **Create pull request** once first.

That's it! We will look at your changes and add them to the app. They appear in the next version.

## Add a new language

1. Open the [English file](../lib/l10n/app_en.arb) and copy everything in it.
2. Open the [`lib/l10n`](../lib/l10n) folder and press **Add file** → **Create new file**.
3. Name the file `app_` + your language code + `.arb`, for example `app_ja.arb` for Japanese, and paste the text.
4. Change these lines at the top of the file:
   - `@@locale`: your language code, the same as in the file name
   - `localeNativeName`: the name of your language, written in your language, for example `日本語`
   - `localeTranslator`: your name
5. Translate the texts. You do not have to finish everything: leave the English text where you are not done.
6. Send it the same way as a correction: **Commit changes...** → **Propose changes** → **Create pull request**.

Parts whose name starts with `@` are notes. You do not need to translate or delete them.

A red ✗ may appear on the page of a new language. It is not a problem with your translation: a new language also needs some settings, and we will add them.

## Symbols to keep

Some texts contain symbols that the app needs. Please keep them as they are:

| Symbol | Meaning | Example |
|---|---|---|
| `{count}`, `{star}` | The app puts a number or a name here. You can move it within the sentence. | `{count} minutes ago` → `vor {count} Minuten` |
| `\n` | Line break | |
| `\"` | Quotation mark inside a text | |
| `"` at both ends and `,` at the end | Marks where a text starts and ends | |

Some texts change with the number, such as "1 minute" and "2 minutes". Only translate the words and keep the rest:

```
{count, plural, =1{1 minute ago} other{{count} minutes ago}}
{count, plural, =1{vor 1 Minute} other{vor {count} Minuten}}
```

If your language does not change with the number, simply write `{count} 分前`, as Japanese does. If your language needs more forms, you can add `one`, `few` or `many`, but always keep `other`; the Russian and Polish files have examples.

## App name and notifications on Android

The app name on the Android home screen and the pairing notifications are in another place: the `strings.xml` files in [`android/app/src/main/res`](../android/app/src/main/res). Each language has its own folder, named `values-` + language code, for example `values-ja` for Japanese.

A few folders have a different name from the file in `lib/l10n`:

| Language | App text | Android folder |
|---|---|---|
| English | `app_en.arb` | `values` |
| Traditional Chinese | `app_zh.arb` | `values-zh-rTW` |
| Simplified Chinese | `app_zh_Hans.arb` | `values-zh-rCN` |
| Portuguese (Brazil) | `app_pt_BR.arb` | `values-pt-rBR` |
| Hebrew | `app_he.arb` | `values-iw` |
| Norwegian | `app_no.arb` | `values-nb` |

Only translate the text between `>` and `</string>`. Write quotation marks as `\"` and apostrophes as `\'`.

## Your name in the app

The Contributors page of the app lists the translators of each language. To be listed, write your name in `localeTranslator` at the top of your language's file. If someone is already listed, add your name after theirs.

```
"localeTranslator": "Your name",
```

To link your name to your page:

```
"localeTranslator": "<a href=\"https://github.com/your-account\">Your name</a>",
```

Thank you for your help!

---

# 翻譯說明

[English](#translating) | 繁體中文

發現翻譯怪怪的，或是想讓 App 支援您的語言嗎？只要用 GitHub 網頁就能完成，不用安裝任何東西，也不需要會寫程式，只要有免費的 GitHub 帳號就可以。

只是想回報翻譯錯誤的話，[開一個 issue](https://github.com/GoneTone/genshin-impact-wish-gacha-analyzer/issues/new) 告訴我們是哪個語言、目前的文字，以及應該怎麼寫，我們會幫您修改。

## 開始之前

- **請優先參考繁體中文，其次為英文。** App 的原文是繁體中文，看不懂中文的話再參考英文。
- **遊戲用語請用官方譯名。** 卡池、類型等名稱在各語言的官方譯名，可以查[術語表](術語表.md)。遊戲沒有您的語言時，請保留英文名稱。
- **語氣和標點**請和同語言的其他文字一致。

## 文字放在哪裡

App 裡的文字都放在 [`lib/l10n`](../lib/l10n) 資料夾，一個語言一個檔案：

| 語言 | 檔案 |
|---|---|
| 繁體中文（原文） | [`app_zh.arb`](../lib/l10n/app_zh.arb) |
| 英文 | [`app_en.arb`](../lib/l10n/app_en.arb) |
| 其他語言 | `app_` 加上語言代碼，例如日文是 [`app_ja.arb`](../lib/l10n/app_ja.arb) |

每一行是一段文字，左邊是名稱，右邊是 App 顯示的內容。**只要翻譯右邊就好。** 例如繁體中文和日文的檔案分別是：

```
"contributorsTitle": "貢獻名單",
"contributorsTitle": "貢献者一覧",
```

不確定文字出現在哪裡時，可以用左邊的名稱到繁體中文或英文的檔案裡搜尋，有些文字下方的 `description` 會說明用在什麼地方。

## 修正翻譯

1. 登入 GitHub，在 [`lib/l10n`](../lib/l10n) 開啟您要修改的語言檔案。
2. 按檔案內容右上方的鉛筆圖示。第一次修改時，GitHub 會請您先建立一份自己的副本，按 **Fork this repository** 即可。
3. 改好文字後，按 **Commit changes...**，再按 **Propose changes**。
4. 簡單寫一下改了什麼，再按 **Create pull request** 送出。如果沒看到可以填寫的欄位，請先按一次 **Create pull request**。

這樣就完成了！我們確認後會把您的修改加進 App，下一個版本就看得到。

## 新增語言

1. 開啟[英文檔案](../lib/l10n/app_en.arb)，複製全部內容。
2. 到 [`lib/l10n`](../lib/l10n) 資料夾，按 **Add file** → **Create new file**。
3. 檔名填 `app_` 加上語言代碼和 `.arb`，例如日文是 `app_ja.arb`，然後貼上剛才複製的內容。
4. 修改檔案最上面的這幾行：
   - `@@locale`：語言代碼，和檔名裡的一樣
   - `localeNativeName`：用該語言寫出語言名稱，例如 `日本語`
   - `localeTranslator`：您的名字
5. 開始翻譯。不用一次翻完，還沒翻譯的地方保留英文就好。
6. 送出方式和修正翻譯一樣：**Commit changes...** → **Propose changes** → **Create pull request**。

名稱開頭是 `@` 的部分是註解，不用翻譯，也不用刪除。

新增語言時，頁面上可能會出現紅色的 ✗。這不是您的翻譯有問題，而是新語言還需要一些設定，我們會處理。

## 要保留的符號

有些文字裡有 App 需要的符號，請照原樣保留：

| 符號 | 意思 | 範例 |
|---|---|---|
| `{count}`、`{star}` | App 會在這裡填入數字或名稱，可以依語順調整位置 | `{count} 分鐘前` → `vor {count} Minuten` |
| `\n` | 換行 | |
| `\"` | 文字裡的引號 | |
| 前後的 `"` 和行尾的 `,` | 標示一段文字的開頭和結尾 | |

有些語言的文字會隨數量變化，例如英文的「1 minute」和「2 minutes」。請只翻譯文字，其他部分保留：

```
{count, plural, =1{1 minute ago} other{{count} minutes ago}}
{count, plural, =1{vor 1 Minute} other{vor {count} Minuten}}
```

如果您的語言不會隨數量變化，像日文一樣直接寫 `{count} 分前` 就可以。如果需要更多種變化，可以加上 `one`、`few` 或 `many`，但 `other` 一定要保留，寫法可以參考俄文和波蘭文的檔案。

## Android 的 App 名稱和通知

Android 桌面上的 App 名稱和配對通知放在另一個地方：[`android/app/src/main/res`](../android/app/src/main/res) 裡的 `strings.xml`。每個語言有自己的資料夾，名稱是 `values-` 加上語言代碼，例如日文是 `values-ja`。

有幾個語言的資料夾名稱和 `lib/l10n` 的檔名不同：

| 語言 | App 內的文字 | Android 資料夾 |
|---|---|---|
| 英文 | `app_en.arb` | `values` |
| 繁體中文 | `app_zh.arb` | `values-zh-rTW` |
| 簡體中文 | `app_zh_Hans.arb` | `values-zh-rCN` |
| 葡萄牙文（巴西） | `app_pt_BR.arb` | `values-pt-rBR` |
| 希伯來文 | `app_he.arb` | `values-iw` |
| 挪威文 | `app_no.arb` | `values-nb` |

只要翻譯 `>` 和 `</string>` 之間的文字。雙引號請寫成 `\"`，單引號請寫成 `\'`。

## 在 App 裡列出您的名字

App 的「貢獻名單」頁會列出每個語言的翻譯者。想列名的話，請在您翻譯的語言檔案最上面，把名字填入 `localeTranslator`；如果已經有其他人的名字，請加在後面。

```
"localeTranslator": "您的名字",
```

想讓名字連到您的個人頁面的話，可以這樣寫：

```
"localeTranslator": "<a href=\"https://github.com/您的帳號\">您的名字</a>",
```

謝謝您的協助！
