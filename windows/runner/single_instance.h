#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

// 同一個 exe（以完整路徑判斷）已有執行個體在跑時，把它的視窗交給前景並回傳 true，
// 呼叫端應直接結束；否則回傳 false 照常啟動。視窗尚未顯示時最多等 10 秒，等不到就照常啟動。
// 成功建立的 mutex 由本函式持有到行程結束，任何判斷失敗都回傳 false，寧可多開也不能打不開。
bool HandOffToRunningInstance();

#endif  // RUNNER_SINGLE_INSTANCE_H_
