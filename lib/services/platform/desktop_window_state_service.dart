import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/desktop_window_state.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/utils/device.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class DesktopWindowStateService with WindowListener {
  DesktopWindowStateService._();

  static final DesktopWindowStateService instance =
      DesktopWindowStateService._();

  static const Duration _saveDebounce = Duration(milliseconds: 350);
  static const Duration _programmaticEchoGuard = Duration(milliseconds: 250);
  static const Duration _macFullScreenTimeout = Duration(seconds: 2);

  final AsyncSerialQueue _queue = AsyncSerialQueue();

  Timer? _saveDebounceTimer;
  Completer<void>? _leaveFullScreenCompleter;
  bool _attached = false;
  bool _startupReady = false;
  int _suppressDepth = 0;
  DateTime? _suppressUntil;

  bool _isInPip = false;
  double? _activePipWidth;
  DesktopWindowState? _lastKnownNormalState;
  DesktopWindowState? _prePipSnapshot;

  VoidCallback? onPipForceExited;

  bool get _isSuppressed {
    if (_suppressDepth > 0) return true;
    final until = _suppressUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  Future<DesktopWindowState> prepareStartup() async {
    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    final saved = _loadState();
    final resolved = resolveRestoredWindowState(
      saved: saved,
      defaultSize: defaultSize,
      maxWorkAreaSize: await _getPrimaryWorkAreaSize(),
    );
    if (saved != null) {
      _lastKnownNormalState = resolved;
    }
    return resolved;
  }

  Future<void> applyStartupPostShow(DesktopWindowState plan) async {
    try {
      if (plan.isMaximized) {
        await _runSuppressed(windowManager.maximize);
      } else {
        _suppressUntil = DateTime.now().add(_programmaticEchoGuard);
      }
    } catch (e) {
      KazumiLogger().w('WindowState: restore maximized state failed', error: e);
    } finally {
      _startupReady = true;
    }
  }

  void attach() {
    if (!isDesktop() || _attached) return;
    _attached = true;
    windowManager.addListener(this);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    _cancelDebounce();
    _completeLeaveFullScreen();
    windowManager.removeListener(this);
  }

  Future<void> flushPendingSave() async {
    if (!isDesktop() || !_startupReady) return;
    _cancelDebounce();
    try {
      await _queue.run(_captureAndPersistLocked);
    } catch (e) {
      KazumiLogger().w('WindowState: flush failed', error: e);
    }
  }

  Future<void> enterPip({required double aspectRatio}) =>
      _queue.run(() => _enterPipLocked(aspectRatio));

  Future<void> exitPip() => _queue.run(_exitPipLocked);

  Future<void> resetToDefault() {
    return _queue.run(() async {
      try {
        await _resetToDefaultLocked();
      } catch (e) {
        KazumiLogger().w('WindowState: reset failed', error: e);
      }
    });
  }

  @override
  void onWindowResize() {
    if (!_startupReady || _isSuppressed) return;
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(_saveDebounce, () {
      if (!_startupReady || _isSuppressed) return;
      unawaited(_queue.run(_captureAndPersistLocked));
    });
  }

  @override
  void onWindowResized() => _enqueueImmediateSave();

  @override
  void onWindowMaximize() => _enqueueImmediateSave();

  @override
  void onWindowUnmaximize() => _enqueueImmediateSave();

  @override
  void onWindowLeaveFullScreen() => _completeLeaveFullScreen();

  void _enqueueImmediateSave() {
    if (!_startupReady || _isSuppressed) return;
    _cancelDebounce();
    unawaited(_queue.run(_captureAndPersistLocked));
  }

  void _cancelDebounce() {
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = null;
  }

  void _completeLeaveFullScreen() {
    final completer = _leaveFullScreenCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    _leaveFullScreenCompleter = null;
  }

  Future<void> _captureAndPersistLocked() async {
    try {
      if (await windowManager.isMinimized() ||
          await windowManager.isFullScreen()) {
        return;
      }

      if (_isInPip) {
        if (!await windowManager.isMaximized()) {
          final size = await windowManager.getSize();
          if (size.width >= minDesktopPipWidth - 1 &&
              size.height >= minDesktopPipHeight - 1) {
            _activePipWidth = size.width;
          }
        }
        return;
      }

      if (await windowManager.isMaximized()) {
        final updated = await _fallbackState(isMaximized: true);
        _lastKnownNormalState = updated;
        await _saveState(updated);
        return;
      }

      final size = await windowManager.getSize();
      if (size.width < minDesktopWindowSize.width - 1 ||
          size.height < minDesktopWindowSize.height - 1) {
        return;
      }
      final state = DesktopWindowState(
        width: size.width,
        height: size.height,
      );
      _lastKnownNormalState = state;
      await _saveState(state);
    } catch (e) {
      KazumiLogger().w('WindowState: capture failed', error: e);
    }
  }

  Future<void> _enterPipLocked(double aspectRatio) async {
    _cancelDebounce();
    final workArea = await _getCurrentDisplayWorkAreaSize();

    if (!_isInPip) {
      final isFullScreen = await windowManager.isFullScreen();
      final isMaximized = await windowManager.isMaximized();
      final isMinimized = await windowManager.isMinimized();

      if (!isFullScreen && !isMaximized && !isMinimized) {
        final size = await windowManager.getSize();
        if (size.width >= minDesktopWindowSize.width - 1 &&
            size.height >= minDesktopWindowSize.height - 1) {
          final current = DesktopWindowState(
            width: size.width,
            height: size.height,
          );
          _lastKnownNormalState = current;
          _prePipSnapshot = current;
          await _saveState(current);
        } else {
          _prePipSnapshot = await _fallbackState(isMaximized: false);
        }
      } else {
        final wasMaximized = isMaximized ||
            (isFullScreen &&
                (_lastKnownNormalState ?? _loadState())?.isMaximized == true);
        _prePipSnapshot = await _fallbackState(isMaximized: wasMaximized);
      }

      _isInPip = true;
      _activePipWidth = null;
      final pipSize = resolvePipWindowSize(
        aspectRatio: aspectRatio,
        maxWorkAreaSize: workArea,
      );

      await _runSuppressed(() async {
        if (isFullScreen) await _exitFullScreen();
        if (isMinimized) {
          await _waitUntilCleared(
            windowManager.restore,
            windowManager.isMinimized,
          );
        }
        if (isMaximized || await windowManager.isMaximized()) {
          await _waitUntilCleared(
            windowManager.unmaximize,
            windowManager.isMaximized,
          );
        }
        await windowManager.setAlwaysOnTop(true);
        await windowManager.setMinimumSize(
          const Size(minDesktopPipWidth, minDesktopPipHeight),
        );
        await windowManager.setAspectRatio(aspectRatio);
        await windowManager.setSize(pipSize);
      });
      _activePipWidth = pipSize.width;
      return;
    }

    // Already in PiP (e.g. aspect ratio updated after video dimensions load).
    final currentSize = await windowManager.getSize();
    final pipSize = resolvePipWindowSize(
      aspectRatio: aspectRatio,
      desiredWidth: _activePipWidth ??
          (currentSize.width > 0 ? currentSize.width : null),
      maxWorkAreaSize: workArea,
    );

    await _runSuppressed(() async {
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setMinimumSize(
        const Size(minDesktopPipWidth, minDesktopPipHeight),
      );
      await windowManager.setAspectRatio(aspectRatio);
      await windowManager.setSize(pipSize);
    });
    _activePipWidth = pipSize.width;
  }

  Future<void> _exitPipLocked() async {
    _cancelDebounce();
    _isInPip = false;
    _activePipWidth = null;

    final snapshot = _prePipSnapshot;
    _prePipSnapshot = null;

    final resolved = resolveRestoredWindowState(
      saved: snapshot ?? _loadState(),
      defaultSize: defaultMainWindowSizeFor(
        lowResolution: await isLowResolution(),
      ),
      maxWorkAreaSize: await _getCurrentDisplayWorkAreaSize(),
    );

    await _runSuppressed(() async {
      if (await windowManager.isFullScreen()) await _exitFullScreen();
      if (await windowManager.isMaximized()) {
        await _waitUntilCleared(
          windowManager.unmaximize,
          windowManager.isMaximized,
        );
      }
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setAspectRatio(0);
      await windowManager.setMinimumSize(minDesktopWindowSize);
      await windowManager.setSize(resolved.size);
      await windowManager.center();
      if (resolved.isMaximized) {
        await windowManager.maximize();
      }
    });
  }

  Future<void> _resetToDefaultLocked() async {
    _cancelDebounce();
    final wasInPip = _isInPip;
    _isInPip = false;
    _activePipWidth = null;
    _prePipSnapshot = null;
    _lastKnownNormalState = null;

    try {
      await GStorage.resetSettings([SettingsKeys.desktopWindowState]);
    } catch (e) {
      KazumiLogger().w('WindowState: clear state failed on reset', error: e);
    }
    if (wasInPip) {
      onPipForceExited?.call();
    }

    final resolved = resolveRestoredWindowState(
      saved: null,
      defaultSize: defaultMainWindowSizeFor(
        lowResolution: await isLowResolution(),
      ),
      maxWorkAreaSize: await _getPrimaryWorkAreaSize(),
    );

    await _runSuppressed(() async {
      if (await windowManager.isFullScreen()) await _exitFullScreen();
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setAspectRatio(0);
      if (await windowManager.isMinimized()) {
        await _waitUntilCleared(
          windowManager.restore,
          windowManager.isMinimized,
        );
      }
      if (await windowManager.isMaximized()) {
        await _waitUntilCleared(
          windowManager.unmaximize,
          windowManager.isMaximized,
        );
      }
      await windowManager.setMinimumSize(minDesktopWindowSize);
      await windowManager.setSize(resolved.size);
      await windowManager.center();
      await windowManager.show();
      await windowManager.focus();
    });
  }

  Future<DesktopWindowState> _fallbackState({required bool isMaximized}) async {
    final base = _lastKnownNormalState ?? _loadState();
    if (base != null) return base.copyWith(isMaximized: isMaximized);
    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    return DesktopWindowState(
      width: defaultSize.width,
      height: defaultSize.height,
      isMaximized: isMaximized,
    );
  }

  Future<void> _exitFullScreen() async {
    if (Platform.isMacOS) {
      final completer = Completer<void>();
      _leaveFullScreenCompleter = completer;
      try {
        await windowManager.setFullScreen(false);
        await completer.future.timeout(_macFullScreenTimeout, onTimeout: () {});
      } finally {
        if (identical(_leaveFullScreenCompleter, completer)) {
          _leaveFullScreenCompleter = null;
        }
      }
      return;
    }
    await windowManager.setFullScreen(false);
    if (Platform.isWindows) {
      await Future<void>.delayed(const Duration(milliseconds: 32));
    }
  }

  // window_manager posts SC_RESTORE asynchronously on Windows; wait for it to
  // settle so subsequent setSize/center calls are not overwritten.
  Future<void> _waitUntilCleared(
    Future<void> Function() action,
    Future<bool> Function() isStillActive,
  ) async {
    await action();
    if (!Platform.isWindows) return;
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!await isStillActive()) break;
    }
  }

  Future<void> _runSuppressed(Future<void> Function() action) async {
    _suppressDepth++;
    try {
      await action();
    } finally {
      _suppressDepth--;
      _suppressUntil = DateTime.now().add(_programmaticEchoGuard);
    }
  }

  Future<Size?> _getCurrentDisplayWorkAreaSize() async {
    try {
      final wmBounds = await windowManager.getBounds();
      final displays = await screenRetriever.getAllDisplays();
      final matched = selectDisplayWorkAreaSize(
        wmBounds: wmBounds,
        displays: [
          for (final display in displays)
            DesktopDisplayMetrics.fromScreenMetrics(
              size: display.size,
              visiblePosition: display.visiblePosition,
              visibleSize: display.visibleSize,
              scaleFactor: display.scaleFactor?.toDouble(),
              isWindows: Platform.isWindows,
            ),
        ],
        isWindows: Platform.isWindows,
        windowDevicePixelRatio: windowManager.getDevicePixelRatio(),
      );
      if (matched != null) return matched;
    } catch (e) {
      KazumiLogger().w('WindowState: query current display failed', error: e);
    }
    return _getPrimaryWorkAreaSize();
  }

  Future<Size?> _getPrimaryWorkAreaSize() async {
    try {
      final primary = await screenRetriever.getPrimaryDisplay();
      return primary.visibleSize ?? primary.size;
    } catch (e) {
      KazumiLogger().w('WindowState: query primary display failed', error: e);
      return null;
    }
  }

  DesktopWindowState? _loadState() => DesktopWindowState.tryParse(
        GStorage.getSetting(SettingsKeys.desktopWindowState),
      );

  Future<void> _saveState(DesktopWindowState state) => GStorage.putSetting(
        SettingsKeys.desktopWindowState,
        state.toJsonString(),
      );
}
