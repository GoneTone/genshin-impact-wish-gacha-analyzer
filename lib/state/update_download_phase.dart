/// 新版下載狀態（Android 與 Windows 共用）。
enum UpdateDownloadPhase {
  /// 尚未開始，或使用者拒絕更新、接續中的下載中止後回到的初始狀態。
  idle,

  /// 正在下載新版。
  downloading,

  /// 下載完成，等待使用者確認安裝。
  downloaded,

  /// 下載或更新無法進行；可再次開始。
  failed,
}

/// 新版下載進度（位元組）；[total] 小於等於 0 代表還不知道總大小。
typedef UpdateDownloadProgress = ({int bytes, int total});
