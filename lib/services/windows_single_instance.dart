/// Windows runner 偵測到已有一份在執行、卻仍照常啟動時帶入的參數前綴（見 `windows/runner/main.cpp`）。
const _fallbackArgPrefix = '--single-instance-fallback=';

/// 從啟動參數 [args] 取出 Windows runner 照常啟動的原因（`no-window`／`window-gone`／
/// `hidden-timeout`）；runner 沒有改走照常啟動時回傳 null。
String? singleInstanceFallbackReason(List<String> args) {
  for (final arg in args) {
    if (arg.startsWith(_fallbackArgPrefix)) {
      final reason = arg.substring(_fallbackArgPrefix.length);
      return reason.isEmpty ? null : reason;
    }
  }
  return null;
}
