import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/desktop_window_bounds.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/utils/device.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

class StartupWindowPlan {
  const StartupWindowPlan({
    required this.size,
    required this.minimumSize,
    required this.center,
    required this.isMaximized,
    this.position,
  });

  final Size size;
  final Size minimumSize;
  final Offset? position;
  final bool center;
  final bool isMaximized;
}

class DesktopWindowBoundsService with WindowListener {
  DesktopWindowBoundsService._();

  static final DesktopWindowBoundsService instance =
      DesktopWindowBoundsService._();

  static const String resetWindowArg = '--reset-window';
  static const Duration _saveDebounce = Duration(milliseconds: 350);
  static const Duration _programmaticEchoGuard = Duration(milliseconds: 250);

  final AsyncSerialQueue _queue = AsyncSerialQueue();

  Timer? _saveDebounceTimer;
  Timer? _linuxMoveRescueTimer;
  bool _attached = false;
  bool _startupReady = false;
  int _suppressDepth = 0;
  DateTime? _suppressUntil;

  bool _isInPip = false;
  double? _activePipWidth;
  DesktopWindowBounds? _lastKnownNormalBounds;
  DesktopWindowBounds? _prePipSnapshot;

  VoidCallback? onPipForceExited;

  bool get _isSuppressed {
    if (_suppressDepth > 0) return true;
    final until = _suppressUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  Future<StartupWindowPlan> prepareStartup({
    bool resetToDefault = false,
  }) async {
    if (resetToDefault) {
      try {
        await _clearPersistedBounds();
      } catch (e) {
        KazumiLogger().w('WindowBounds: clear bounds failed on startup', error: e);
      }
    }

    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    final saved = resetToDefault ? null : _loadMainBounds();
    final resolved = resolveRestoredWindowBounds(
      saved: saved,
      defaultSize: defaultSize,
      displays: await _getDisplayWorkAreas(),
      minSize: minDesktopWindowSize,
    );

    if (saved != null) {
      _lastKnownNormalBounds = DesktopWindowBounds(
        width: resolved.size.width,
        height: resolved.size.height,
        x: resolved.position?.dx,
        y: resolved.position?.dy,
        isMaximized: resolved.isMaximized,
      );
      if (resolved.wasAdjusted) {
        try {
          await _saveMainBounds(_lastKnownNormalBounds!);
        } catch (e) {
          KazumiLogger()
              .w('WindowBounds: persist adjusted bounds failed', error: e);
        }
      }
    }

    return StartupWindowPlan(
      size: resolved.size,
      minimumSize: minDesktopWindowSize,
      position: resolved.position,
      center: resolved.center,
      isMaximized: resolved.isMaximized,
    );
  }

  Future<void> applyStartupPosition(StartupWindowPlan plan) async {
    if (plan.center || plan.position == null) return;
    try {
      await _runSuppressed(() async {
        await windowManager.setPosition(_toWmPosition(plan.position!));
      });
    } catch (e) {
      KazumiLogger().w('WindowBounds: restore position failed', error: e);
    }
  }

  Future<void> applyStartupPostShow(StartupWindowPlan plan) async {
    try {
      if (plan.isMaximized) {
        await _runSuppressed(windowManager.maximize);
      } else {
        _suppressUntil = DateTime.now().add(_programmaticEchoGuard);
      }
    } catch (e) {
      KazumiLogger().w('WindowBounds: restore maximized state failed', error: e);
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
    _cancelTimers();
    windowManager.removeListener(this);
  }

  Future<void> flushPendingSave() async {
    if (!isDesktop() || !_startupReady) return;
    _cancelTimers();
    try {
      await _queue.run(_captureAndPersistLocked);
    } catch (e) {
      KazumiLogger().w('WindowBounds: flush failed', error: e);
    }
  }

  Future<void> enterPip({required double aspectRatio}) =>
      _queue.run(() => _enterPipLocked(aspectRatio));

  Future<void> exitPip() => _queue.run(_exitPipLocked);

  Future<void> resetToDefault() => _queue.run(_resetToDefaultLocked);

  Future<void> showAndEnsureVisible() {
    return _queue.run(() async {
      await windowManager.show();
      await windowManager.focus();
      await _rescueIfOffScreenLocked();
    });
  }

  @override
  void onWindowResize() {
    if (!_startupReady || _isSuppressed) return;
    _scheduleDebouncedSave();
  }

  @override
  void onWindowResized() => _enqueueImmediateSave();

  @override
  void onWindowMaximize() => _enqueueImmediateSave();

  @override
  void onWindowUnmaximize() => _enqueueImmediateSave();

  @override
  void onWindowMove() {
    if (!_startupReady || _isSuppressed) return;
    _scheduleDebouncedSave();
    // Linux does not emit onWindowMoved, so rescue after move settles.
    if (Platform.isLinux) {
      _linuxMoveRescueTimer?.cancel();
      _linuxMoveRescueTimer = Timer(_saveDebounce, () {
        if (!_startupReady || _isSuppressed) return;
        unawaited(_queue.run(_handleMoveFinishedLocked));
      });
    }
  }

  @override
  void onWindowMoved() {
    if (!_startupReady || _isSuppressed) return;
    _cancelTimers();
    unawaited(_queue.run(_handleMoveFinishedLocked));
  }

  void _enqueueImmediateSave() {
    if (!_startupReady || _isSuppressed) return;
    _saveDebounceTimer?.cancel();
    unawaited(_queue.run(_captureAndPersistLocked));
  }

  void _scheduleDebouncedSave() {
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = Timer(_saveDebounce, () {
      if (!_startupReady || _isSuppressed) return;
      unawaited(_queue.run(_captureAndPersistLocked));
    });
  }

  void _cancelTimers() {
    _saveDebounceTimer?.cancel();
    _saveDebounceTimer = null;
    _linuxMoveRescueTimer?.cancel();
    _linuxMoveRescueTimer = null;
  }

  Future<void> _handleMoveFinishedLocked() async {
    await _rescueIfOffScreenLocked();
    await _captureAndPersistLocked();
  }

  Future<void> _rescueIfOffScreenLocked() async {
    try {
      if (await windowManager.isMinimized() ||
          await windowManager.isFullScreen() ||
          await windowManager.isMaximized()) {
        return;
      }
      final current = await _readCurrentBounds();
      final currentPos = current?.position;
      if (current == null || currentPos == null) return;

      final rescued = rescueMovedWindowPosition(
        position: currentPos,
        size: current.size,
        displays: await _getDisplayWorkAreas(),
      );
      if (rescued == null || (rescued - currentPos).distance < 2.0) return;

      await _runSuppressed(() async {
        await windowManager.setPosition(_toWmPosition(rescued));
      });
    } catch (e) {
      KazumiLogger().w('WindowBounds: off-screen rescue failed', error: e);
    }
  }

  Future<void> _captureAndPersistLocked() async {
    try {
      if (await windowManager.isMinimized() ||
          await windowManager.isFullScreen()) {
        return;
      }

      if (_isInPip) {
        final current = await _readCurrentBounds(
          minSize: const Size(minDesktopPipWidth, minDesktopPipHeight),
        );
        if (current == null) return;
        final displays = await _getDisplayWorkAreas();
        var position = current.position;
        if (position != null) {
          position = rescueMovedWindowPosition(
                position: position,
                size: current.size,
                displays: displays,
              ) ??
              position;
        }
        _activePipWidth = current.width;
        await _savePipBounds(DesktopPipWindowBounds(
          width: current.width,
          x: position?.dx,
          y: position?.dy,
        ));
        return;
      }

      if (await windowManager.isMaximized()) {
        final updated = await _fallbackMainBounds(isMaximized: true);
        _lastKnownNormalBounds = updated;
        await _saveMainBounds(updated);
        return;
      }

      final current = await _readCurrentBounds(minSize: minDesktopWindowSize);
      if (current == null) return;
      final sanitized =
          _sanitizeNormalBounds(current, await _getDisplayWorkAreas());
      _lastKnownNormalBounds = sanitized;
      await _saveMainBounds(sanitized);
    } catch (e) {
      KazumiLogger().w('WindowBounds: capture failed', error: e);
    }
  }

  Future<void> _enterPipLocked(double aspectRatio) async {
    _cancelTimers();
    final displays = await _getDisplayWorkAreas();

    if (!_isInPip) {
      final isFullScreen = await windowManager.isFullScreen();
      final isMaximized = await windowManager.isMaximized();
      final isMinimized = await windowManager.isMinimized();

      if (!isFullScreen && !isMaximized && !isMinimized) {
        final current = await _readCurrentBounds(minSize: minDesktopWindowSize);
        if (current != null) {
          final sanitized = _sanitizeNormalBounds(current, displays);
          _lastKnownNormalBounds = sanitized;
          _prePipSnapshot = sanitized;
          await _saveMainBounds(sanitized);
        }
      } else {
        _prePipSnapshot = await _fallbackMainBounds(isMaximized: isMaximized);
      }

      _isInPip = true;
      _activePipWidth = null;

      final resolvedPip = resolvePipWindowBounds(
        aspectRatio: aspectRatio,
        displays: displays,
        saved: _loadPipBounds(),
      );

      await _runSuppressed(() async {
        if (isFullScreen) await _exitFullScreen();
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
        await windowManager.setSize(resolvedPip.size);
        if (resolvedPip.position != null) {
          await windowManager.setPosition(_toWmPosition(resolvedPip.position!));
        }
      });
      _activePipWidth = resolvedPip.size.width;
      if (resolvedPip.position == null) {
        await _rescueIfOffScreenLocked();
      }
      return;
    }

    // Already in PiP (e.g. aspect ratio updated after video dimensions load).
    final current = await _readCurrentBounds();
    final resolvedPip = resolvePipWindowBounds(
      aspectRatio: aspectRatio,
      displays: displays,
      activePipWidth: current?.width ?? _activePipWidth,
    );

    await _runSuppressed(() async {
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setMinimumSize(
        const Size(minDesktopPipWidth, minDesktopPipHeight),
      );
      await windowManager.setAspectRatio(aspectRatio);
      await windowManager.setSize(resolvedPip.size);
    });
    _activePipWidth = resolvedPip.size.width;
    await _rescueIfOffScreenLocked();
  }

  Future<void> _exitPipLocked() async {
    _cancelTimers();
    if (_isInPip) {
      await _captureAndPersistLocked();
    }
    _isInPip = false;
    _activePipWidth = null;

    final snapshot = _prePipSnapshot;
    _prePipSnapshot = null;

    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    final resolved = resolveRestoredWindowBounds(
      saved: snapshot ?? _loadMainBounds(),
      defaultSize: defaultSize,
      displays: await _getDisplayWorkAreas(),
      minSize: minDesktopWindowSize,
    );

    await _runSuppressed(() async {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setAspectRatio(0);
      await windowManager.setMinimumSize(minDesktopWindowSize);
      await windowManager.setSize(resolved.size);
      if (resolved.center || resolved.position == null) {
        await windowManager.center();
      } else {
        await windowManager.setPosition(_toWmPosition(resolved.position!));
      }
      if (resolved.isMaximized) {
        await windowManager.maximize();
      }
    });
  }

  Future<void> _resetToDefaultLocked() async {
    _cancelTimers();
    final wasInPip = _isInPip;
    _isInPip = false;
    _activePipWidth = null;
    _prePipSnapshot = null;
    _lastKnownNormalBounds = null;

    await _clearPersistedBounds();
    if (wasInPip) {
      onPipForceExited?.call();
    }

    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    final resolved = resolveRestoredWindowBounds(
      saved: null,
      defaultSize: defaultSize,
      displays: await _getDisplayWorkAreas(),
      minSize: minDesktopWindowSize,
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

  Future<DesktopWindowBounds?> _readCurrentBounds({Size? minSize}) async {
    final wmBounds = await windowManager.getBounds();
    if (wmBounds.width <= 0 || wmBounds.height <= 0) return null;
    if (minSize != null &&
        (wmBounds.width < minSize.width - 1 ||
            wmBounds.height < minSize.height - 1)) {
      return null;
    }
    return fromWindowManagerBounds(
      wmBounds,
      isWindows: Platform.isWindows,
      windowDevicePixelRatio: windowManager.getDevicePixelRatio(),
    );
  }

  DesktopWindowBounds _sanitizeNormalBounds(
    DesktopWindowBounds current,
    List<DesktopDisplayWorkArea> displays,
  ) {
    final resolved = resolveRestoredWindowBounds(
      saved: current,
      defaultSize: current.size,
      displays: displays,
      minSize: minDesktopWindowSize,
    );
    return DesktopWindowBounds(
      width: resolved.size.width,
      height: resolved.size.height,
      x: resolved.position?.dx,
      y: resolved.position?.dy,
    );
  }

  Future<DesktopWindowBounds> _fallbackMainBounds({
    required bool isMaximized,
  }) async {
    final base = _lastKnownNormalBounds ?? _loadMainBounds();
    if (base != null) {
      return base.copyWith(isMaximized: isMaximized);
    }
    final defaultSize = defaultMainWindowSizeFor(
      lowResolution: await isLowResolution(),
    );
    return DesktopWindowBounds(
      width: defaultSize.width,
      height: defaultSize.height,
      isMaximized: isMaximized,
    );
  }

  Future<void> _exitFullScreen() async {
    await windowManager.setFullScreen(false);
    if (Platform.isWindows) {
      await Future<void>.delayed(const Duration(milliseconds: 32));
    }
  }

  // window_manager posts SC_RESTORE asynchronously on Windows; wait for it to
  // settle so subsequent setSize/setPosition calls are not overwritten.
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

  Offset _toWmPosition(Offset storedPosition) {
    return toWindowManagerPosition(
      storedPosition,
      isWindows: Platform.isWindows,
      windowDevicePixelRatio: windowManager.getDevicePixelRatio(),
    );
  }

  Future<List<DesktopDisplayWorkArea>> _getDisplayWorkAreas() async {
    try {
      final primary = await screenRetriever.getPrimaryDisplay();
      final all = await screenRetriever.getAllDisplays();
      final ordered = <Display>[
        primary,
        for (final display in all)
          if (!_isSameDisplay(display, primary)) display,
      ];
      return [
        for (final display in ordered)
          DesktopDisplayWorkArea.fromMetrics(
            size: display.size,
            visiblePosition: display.visiblePosition,
            visibleSize: display.visibleSize,
            scaleFactor: display.scaleFactor?.toDouble(),
            isWindows: Platform.isWindows,
          ),
      ];
    } catch (e) {
      KazumiLogger().w('WindowBounds: query displays failed', error: e);
      return const [];
    }
  }

  bool _isSameDisplay(Display a, Display b) {
    if (a.id.isNotEmpty && b.id.isNotEmpty) return a.id == b.id;
    return a.name == b.name &&
        a.size == b.size &&
        a.visiblePosition == b.visiblePosition &&
        a.visibleSize == b.visibleSize;
  }

  DesktopWindowBounds? _loadMainBounds() => DesktopWindowBounds.tryParse(
        GStorage.getSetting(SettingsKeys.desktopWindowBounds),
      );

  Future<void> _saveMainBounds(DesktopWindowBounds bounds) =>
      GStorage.putSetting(
        SettingsKeys.desktopWindowBounds,
        bounds.toJsonString(),
      );

  DesktopPipWindowBounds? _loadPipBounds() => DesktopPipWindowBounds.tryParse(
        GStorage.getSetting(SettingsKeys.desktopPipWindowBounds),
      );

  Future<void> _savePipBounds(DesktopPipWindowBounds bounds) =>
      GStorage.putSetting(
        SettingsKeys.desktopPipWindowBounds,
        bounds.toJsonString(),
      );

  Future<void> _clearPersistedBounds() => GStorage.resetSettings([
        SettingsKeys.desktopWindowBounds,
        SettingsKeys.desktopPipWindowBounds,
      ]);
}
