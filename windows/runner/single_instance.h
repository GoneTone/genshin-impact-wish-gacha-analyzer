#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>

// 同一個 exe（以完整路徑判斷）已有執行個體在跑時，把它的視窗交給前景並回傳 true，
// 呼叫端應直接結束；否則回傳 false 照常啟動。視窗尚未顯示時最多等 10 秒，等不到就照常啟動。
// 成功建立的 mutex 由本函式持有到行程結束，任何判斷失敗都回傳 false，寧可多開也不能打不開。
// 偵測到已有一份卻仍照常啟動時，把原因（no-window／window-gone／hidden-timeout）寫進
// fallback_reason，交給 Dart 端寫進 log。
bool HandOffToRunningInstance(std::string* fallback_reason);

// 第二份請首份自己還原並切到前景時送的視窗訊息。第二份的權限可能比首份低（例如首份以系統
// 管理員身分執行），系統會擋下它直接操作首份視窗，所以改由首份收到後自己處理。
UINT SingleInstanceActivateMessage();

// 讓 hwnd 接收較低權限行程送來的 SingleInstanceActivateMessage；視窗建立後呼叫一次。
void AllowSingleInstanceActivation(HWND hwnd);

// 收到 SingleInstanceActivateMessage 時呼叫：最小化就還原，再切到前景。
void ActivateRunnerWindow(HWND hwnd);

#endif  // RUNNER_SINGLE_INSTANCE_H_
