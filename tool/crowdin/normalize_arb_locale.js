// 貼到 Crowdin「Custom Post-Export Processor」（Project Settings → File Processors）的程式碼正本；
// 修改後要整段重新貼上。規則同 tool/normalize_arb_locale.dart：`@@locale` 改成 repo 檔名
// `app_<locale>.arb` 的 `<locale>`，因為 Crowdin 會寫入自己的語言 ID（`es-ES`），
// languages_mapping 只改檔名、不改內容。沙箱提供 `content`／`fileName`／`languageId`，改 `content` 即輸出。
//
// 沙箱拿到的 `fileName` 尚未套用 crowdin.yml 的 languages_mapping（zh-CN 給 `app_zh.arb`），
// 所以有對照的語言以 `languageId` 查表；此表須與 crowdin.yml 的 ARB 對照一致。
var mapped = { 'zh-TW': 'zh', 'zh-CN': 'zh_Hans', 'pt-BR': 'pt_BR' };
var named = /(?:^|\/)app_([A-Za-z0-9_]+)\.arb$/.exec(fileName);
if (named) {
  content = content.replace(
    /^(\s*"@@locale"\s*:\s*")[^"]*(")/m,
    '$1' + (mapped[languageId] || named[1]) + '$2'
  );
}
