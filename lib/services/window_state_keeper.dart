import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// 使用者拖拉視窗的下限（寬 × 高，dp）；寬度可以拉到 600 以下以切換成手機排版。
@visibleForTesting
const Size kMinWindowSize = Size(360, 450);

/// 螢幕太小時的預設視窗尺寸，也是預設尺寸計算結果的下限（寬 × 高，dp）。
const Size _kFallbackWindowSize = Size(800, 450);

/// 計算預設視窗大小時留的邊距（dp）。
const double _kMargin = 100;

/// 判斷 saved bounds 是否「在螢幕上」的最低重疊比例。
const double _kOnScreenOverlapRatio = 0.3;

/// 根據工作區大小計算預設視窗尺寸（16:9 比例，留 [margin] 邊距）。
@visibleForTesting
Size computeDefaultWindowSize(Size workArea, {double margin = _kMargin}) {
  final w = workArea.width;
  final h = workArea.height;

  // 極端小螢幕保護：未達 200dp 直接走 fallback
  if (w < 200 || h < 200) {
    return _kFallbackWindowSize;
  }

  late Size raw;
  if (w > h) {
    final height = h - margin;
    raw = Size(height * 16 / 9, height);
  } else if (h > w) {
    final width = (w - margin) * 9 / 16;
    raw = Size(width, width * 16 / 9);
  } else {
    raw = Size(w - margin, h - margin);
  }

  // 兩個維度都低於保底尺寸 → 視為螢幕太小，退回保底尺寸 800×450。
  // 單一維度低於（例如 portrait 螢幕 9:16 寬度<800）則保留比例信任公式，
  // 使用者拖拉的下限另由 setMinimumSize（[kMinWindowSize]）保護。
  if (raw.width < _kFallbackWindowSize.width &&
      raw.height < _kFallbackWindowSize.height) {
    return _kFallbackWindowSize;
  }
  return raw;
}

/// 決定視窗初始 bounds：[saved] 有效且有足夠螢幕重疊時沿用，否則置中公式。
@visibleForTesting
Rect resolveInitialBounds({
  required Rect? saved,
  required List<Rect> displayVisibleRects,
}) {
  final primary = displayVisibleRects.isNotEmpty
      ? displayVisibleRects.first
      : const Rect.fromLTWH(0, 0, 1280, 720);

  Rect formulaCentered() {
    final size = computeDefaultWindowSize(primary.size);
    final dx = primary.left + (primary.width - size.width) / 2;
    final dy = primary.top + (primary.height - size.height) / 2;
    return Rect.fromLTWH(dx, dy, size.width, size.height);
  }

  if (saved == null) return formulaCentered();

  final savedArea = saved.width * saved.height;
  if (savedArea <= 0) return formulaCentered();

  for (final d in displayVisibleRects) {
    final overlap = saved.intersect(d);
    if (overlap.isEmpty) continue;
    final overlapArea = overlap.width * overlap.height;
    if (overlapArea / savedArea >= _kOnScreenOverlapRatio) {
      return saved;
    }
  }
  return formulaCentered();
}

/// 監聽視窗移動/縮放事件並持久化 bounds；重啟時自動恢復上次位置。
class WindowStateKeeper {
  /// 私有建構；透過 [bootstrap] 初始化。
  WindowStateKeeper._(this._prefs, this._window);

  /// App 主視窗；Windows 上由 [bootstrap] 設定，其他平台或找不到視窗時為 null。
  static Window? mainWindow;

  /// SharedPreferences key：視窗左上角 x 座標。
  static const _kX = 'window.state.x';

  /// SharedPreferences key：視窗左上角 y 座標。
  static const _kY = 'window.state.y';

  /// SharedPreferences key：視窗寬度。
  static const _kWidth = 'window.state.width';

  /// SharedPreferences key：視窗高度。
  static const _kHeight = 'window.state.height';

  /// SharedPreferences key：是否最大化。
  static const _kMaximized = 'window.state.isMaximized';

  /// 視窗狀態寫入 debounce 間隔。
  static const _kSaveDebounce = Duration(milliseconds: 800);

  /// SharedPreferences 實例，用於持久化視窗狀態。
  final SharedPreferences _prefs;

  /// 要保存狀態的視窗（即 [mainWindow]）。
  final Window _window;

  /// debounce timer，[_scheduleSave] 使用。
  Timer? _debounceTimer;

  /// 初始化視窗：讀取持久化狀態 → 解析初始 bounds → 套用並顯示 → 開始監聽。
  ///
  /// runner 建立的視窗一開始是隱藏的，要等這裡還原 bounds／最大化後才 show。
  static Future<void> bootstrap() async {
    final log = Logger('app.window');
    // 視窗還隱藏、不是作用中視窗時，getCurrent 會退而找本程序有標題的隱藏頂層視窗。
    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      log.severe('main window not found, window state not restored');
      return;
    }
    mainWindow = window;

    final prefs = await SharedPreferences.getInstance();
    final keeper = WindowStateKeeper._(prefs, window);

    final saved = keeper._loadSaved();
    final wasMaximized = prefs.getBool(_kMaximized) ?? false;

    final bounds = resolveInitialBounds(
      saved: saved,
      displayVisibleRects: _displayWorkAreas(),
    );

    window.minimumSize = kMinWindowSize.toNative();
    window.bounds = bounds.toNative();
    if (wasMaximized) window.maximize();
    window.show();
    window.focus();

    window.addListener(keeper._onWindowEvent);
  }

  /// 各螢幕的工作區，主螢幕排第一（[resolveInitialBounds] 把第一個當主螢幕）。
  static List<Rect> _displayWorkAreas() {
    final rects = <Rect>[];
    for (final display in DisplayManager.instance.getAll()) {
      try {
        final rect = display.workArea.toRect();
        display.isPrimary ? rects.insert(0, rect) : rects.add(rect);
      } finally {
        display.dispose();
      }
    }
    return rects;
  }

  /// 取消 debounce 並立即觸發儲存。
  void _flushNow() {
    _debounceTimer?.cancel();
    unawaited(_saveNow());
  }

  /// 從 SharedPreferences 讀取上次儲存的視窗 bounds；四個值任一缺漏則回傳 null。
  Rect? _loadSaved() {
    final x = _prefs.getDouble(_kX);
    final y = _prefs.getDouble(_kY);
    final w = _prefs.getDouble(_kWidth);
    final h = _prefs.getDouble(_kHeight);
    if (x == null || y == null || w == null || h == null) return null;
    return Rect.fromLTWH(x, y, w, h);
  }

  /// 重設 debounce timer，[_kSaveDebounce] 後觸發儲存。
  void _scheduleSave() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_kSaveDebounce, () => unawaited(_saveNow()));
  }

  /// 立即讀取並儲存目前視窗狀態。
  Future<void> _saveNow() async {
    // 最小化時 Windows 會把視窗移到 (-32000, -32000)，不能存成下次的位置。
    if (_window.isMinimized) return;
    final isMax = _window.isMaximized;
    await _prefs.setBool(_kMaximized, isMax);
    // 最大化時刻意不覆蓋 x/y/w/h，保留上次「非最大化」的值。
    if (!isMax) {
      final b = _window.bounds.toRect();
      await _prefs.setDouble(_kX, b.left);
      await _prefs.setDouble(_kY, b.top);
      await _prefs.setDouble(_kWidth, b.width);
      await _prefs.setDouble(_kHeight, b.height);
    }
  }

  /// 移動／縮放每次變化都會觸發（沒有「拖拉結束」事件），所以走 debounce；
  /// 最大化與還原立即儲存。
  void _onWindowEvent(WindowEvent event) {
    switch (event) {
      case WindowMovedEvent() || WindowResizedEvent():
        _scheduleSave();
      case WindowMaximizedEvent() || WindowRestoredEvent():
        _flushNow();
      default:
        break;
    }
  }
}
