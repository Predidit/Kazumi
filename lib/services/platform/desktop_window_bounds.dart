import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

const Size defaultDesktopWindowSize = Size(1280, 860);
const Size defaultLowResDesktopWindowSize = Size(840, 600);
const Size minDesktopWindowSize = Size(480, 360);

const double defaultDesktopPipWidth = 480;
const double minDesktopPipWidth = 240;
const double minDesktopPipHeight = 135;

// Keep the top drag strip reachable even when titleBarStyle is hidden.
const double _dragStripHeight = 40;
const double _minVisibleDragWidth = 120;
const double _minVisibleDragHeight = 24;

class DesktopDisplayWorkArea {
  const DesktopDisplayWorkArea({
    required this.bounds,
    this.scaleFactor = 1.0,
  });

  // Normalize Windows work areas back to shared physical pixels because
  // screen_retriever scales per monitor while window_manager uses window DPR.
  factory DesktopDisplayWorkArea.fromMetrics({
    required Size size,
    Offset? visiblePosition,
    Size? visibleSize,
    double? scaleFactor,
    required bool isWindows,
  }) {
    final origin = visiblePosition ?? Offset.zero;
    final workSize = visibleSize ?? size;
    if (!isWindows) {
      return DesktopDisplayWorkArea(
        bounds: Rect.fromLTWH(
          origin.dx,
          origin.dy,
          workSize.width,
          workSize.height,
        ),
      );
    }
    final scale = _validPositive(scaleFactor) ?? 1.0;
    return DesktopDisplayWorkArea(
      bounds: Rect.fromLTWH(
        origin.dx * scale,
        origin.dy * scale,
        workSize.width * scale,
        workSize.height * scale,
      ),
      scaleFactor: scale,
    );
  }

  final Rect bounds;
  final double scaleFactor;

  Size get logicalSize => Size(
        bounds.width / scaleFactor,
        bounds.height / scaleFactor,
      );

  Rect windowRectFor(Offset position, Size logicalWindowSize) {
    return Rect.fromLTWH(
      position.dx,
      position.dy,
      logicalWindowSize.width * scaleFactor,
      logicalWindowSize.height * scaleFactor,
    );
  }
}

class DesktopWindowBounds {
  const DesktopWindowBounds({
    required this.width,
    required this.height,
    this.x,
    this.y,
    this.isMaximized = false,
  });

  final double width;
  final double height;
  final double? x;
  final double? y;
  final bool isMaximized;

  Size get size => Size(width, height);

  Offset? get position => (x != null && y != null) ? Offset(x!, y!) : null;

  DesktopWindowBounds copyWith({
    double? width,
    double? height,
    double? x,
    double? y,
    bool? isMaximized,
  }) {
    return DesktopWindowBounds(
      width: width ?? this.width,
      height: height ?? this.height,
      x: x ?? this.x,
      y: y ?? this.y,
      isMaximized: isMaximized ?? this.isMaximized,
    );
  }

  String toJsonString() {
    return jsonEncode(<String, Object?>{
      'width': width,
      'height': height,
      if (x != null && y != null) ...{'x': x, 'y': y},
      'isMaximized': isMaximized,
    });
  }

  static DesktopWindowBounds? tryParse(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final width = _validPositive(_asDouble(decoded['width']));
      final height = _validPositive(_asDouble(decoded['height']));
      if (width == null || height == null) return null;

      final x = _validFinite(_asDouble(decoded['x']));
      final y = _validFinite(_asDouble(decoded['y']));
      final hasPosition = x != null && y != null;

      return DesktopWindowBounds(
        width: width,
        height: height,
        x: hasPosition ? x : null,
        y: hasPosition ? y : null,
        isMaximized: decoded['isMaximized'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

class DesktopPipWindowBounds {
  const DesktopPipWindowBounds({
    required this.width,
    this.x,
    this.y,
  });

  final double width;
  final double? x;
  final double? y;

  Offset? get position => (x != null && y != null) ? Offset(x!, y!) : null;

  String toJsonString() {
    return jsonEncode(<String, Object?>{
      'width': width,
      if (x != null && y != null) ...{'x': x, 'y': y},
    });
  }

  static DesktopPipWindowBounds? tryParse(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final width = _validPositive(_asDouble(decoded['width']));
      if (width == null) return null;

      final x = _validFinite(_asDouble(decoded['x']));
      final y = _validFinite(_asDouble(decoded['y']));
      final hasPosition = x != null && y != null;

      return DesktopPipWindowBounds(
        width: width,
        x: hasPosition ? x : null,
        y: hasPosition ? y : null,
      );
    } catch (_) {
      return null;
    }
  }
}

class ResolvedWindowBounds {
  const ResolvedWindowBounds({
    required this.size,
    this.position,
    required this.center,
    this.isMaximized = false,
    this.wasAdjusted = false,
  });

  final Size size;
  final Offset? position;
  final bool center;
  final bool isMaximized;
  final bool wasAdjusted;
}

class ResolvedPipWindowBounds {
  const ResolvedPipWindowBounds({
    required this.size,
    this.position,
    this.wasAdjusted = false,
  });

  final Size size;
  final Offset? position;
  final bool wasAdjusted;
}

Size defaultMainWindowSizeFor({required bool lowResolution}) {
  return lowResolution
      ? defaultLowResDesktopWindowSize
      : defaultDesktopWindowSize;
}

Offset toWindowManagerPosition(
  Offset storedPosition, {
  required bool isWindows,
  required double windowDevicePixelRatio,
}) {
  if (!isWindows) return storedPosition;
  final dpr = _validPositive(windowDevicePixelRatio) ?? 1.0;
  return Offset(storedPosition.dx / dpr, storedPosition.dy / dpr);
}

DesktopWindowBounds fromWindowManagerBounds(
  Rect wmBounds, {
  required bool isWindows,
  required double windowDevicePixelRatio,
  bool isMaximized = false,
}) {
  final dpr = isWindows ? (_validPositive(windowDevicePixelRatio) ?? 1.0) : 1.0;
  return DesktopWindowBounds(
    width: wmBounds.width,
    height: wmBounds.height,
    x: wmBounds.left * dpr,
    y: wmBounds.top * dpr,
    isMaximized: isMaximized,
  );
}

ResolvedWindowBounds resolveRestoredWindowBounds({
  required DesktopWindowBounds? saved,
  required Size defaultSize,
  required List<DesktopDisplayWorkArea> displays,
  Size minSize = minDesktopWindowSize,
}) {
  final validDisplays = _filterValidDisplays(displays);
  final primaryDisplay = validDisplays.isNotEmpty ? validDisplays.first : null;

  if (saved == null) {
    final size = _clampSizeToDisplay(defaultSize, minSize, primaryDisplay);
    return ResolvedWindowBounds(size: size, center: true);
  }

  if (validDisplays.isEmpty) {
    final size = Size(
      math.max(saved.width, minSize.width),
      math.max(saved.height, minSize.height),
    );
    return ResolvedWindowBounds(
      size: size,
      center: true,
      isMaximized: saved.isMaximized,
      wasAdjusted: saved.position != null || size != saved.size,
    );
  }

  final savedPosition = saved.position;
  if (savedPosition == null) {
    final size = _clampSizeToDisplay(saved.size, minSize, primaryDisplay);
    return ResolvedWindowBounds(
      size: size,
      center: true,
      isMaximized: saved.isMaximized,
      wasAdjusted: size != saved.size,
    );
  }

  final targetDisplay = _findBestIntersectingDisplay(
    savedPosition,
    saved.size,
    validDisplays,
  );
  if (targetDisplay == null) {
    final size = _clampSizeToDisplay(saved.size, minSize, primaryDisplay);
    return ResolvedWindowBounds(
      size: size,
      center: true,
      isMaximized: saved.isMaximized,
      wasAdjusted: true,
    );
  }

  final clampedSize = _clampSizeToDisplay(saved.size, minSize, targetDisplay);
  final sizeChanged = clampedSize != saved.size;

  if (!sizeChanged &&
      _isTopDragStripReachable(savedPosition, clampedSize, validDisplays)) {
    return ResolvedWindowBounds(
      size: clampedSize,
      position: savedPosition,
      center: false,
      isMaximized: saved.isMaximized,
    );
  }

  final clampedPosition = _clampPositionToDisplay(
    savedPosition,
    clampedSize,
    targetDisplay,
  );
  return ResolvedWindowBounds(
    size: clampedSize,
    position: clampedPosition,
    center: false,
    isMaximized: saved.isMaximized,
    wasAdjusted: sizeChanged || clampedPosition != savedPosition,
  );
}

/// Returns a clamped position inside the nearest display if the window's top
/// drag strip is no longer reachable, or null when the window is already safe.
Offset? rescueMovedWindowPosition({
  required Offset position,
  required Size size,
  required List<DesktopDisplayWorkArea> displays,
}) {
  final validDisplays = _filterValidDisplays(displays);
  if (validDisplays.isEmpty) return null;
  if (_isTopDragStripReachable(position, size, validDisplays)) return null;

  final target = _findBestIntersectingDisplay(position, size, validDisplays) ??
      _findNearestDisplay(position, size, validDisplays);
  return _clampPositionToDisplay(position, size, target);
}

ResolvedPipWindowBounds resolvePipWindowBounds({
  required double aspectRatio,
  required List<DesktopDisplayWorkArea> displays,
  DesktopPipWindowBounds? saved,
  double? activePipWidth,
}) {
  final safeRatio = _validPositive(aspectRatio) ?? (16 / 9);
  final validDisplays = _filterValidDisplays(displays);
  final desiredWidth = _validPositive(activePipWidth) ??
      saved?.width ??
      defaultDesktopPipWidth;
  final rawSize = Size(desiredWidth, desiredWidth / safeRatio);

  if (validDisplays.isEmpty) {
    return ResolvedPipWindowBounds(
      size: _fitPipSize(rawSize, safeRatio, null),
      wasAdjusted: saved?.position != null,
    );
  }

  final savedPosition = saved?.position;
  DesktopDisplayWorkArea? targetDisplay;
  if (savedPosition != null) {
    targetDisplay = _findBestIntersectingDisplay(
      savedPosition,
      rawSize,
      validDisplays,
    );
  }
  final effectiveDisplay = targetDisplay ?? validDisplays.first;
  final fittedSize = _fitPipSize(rawSize, safeRatio, effectiveDisplay);

  if (savedPosition == null || targetDisplay == null) {
    return ResolvedPipWindowBounds(
      size: fittedSize,
      wasAdjusted: savedPosition != null || fittedSize != rawSize,
    );
  }

  if (fittedSize == rawSize &&
      _isTopDragStripReachable(savedPosition, fittedSize, validDisplays)) {
    return ResolvedPipWindowBounds(
      size: fittedSize,
      position: savedPosition,
    );
  }

  final clampedPosition = _clampPositionToDisplay(
    savedPosition,
    fittedSize,
    targetDisplay,
  );
  return ResolvedPipWindowBounds(
    size: fittedSize,
    position: clampedPosition,
    wasAdjusted: fittedSize != rawSize || clampedPosition != savedPosition,
  );
}

Size _fitPipSize(
  Size desired,
  double aspectRatio,
  DesktopDisplayWorkArea? display,
) {
  final maxW = display?.logicalSize.width ?? double.infinity;
  final maxH = display?.logicalSize.height ?? double.infinity;
  final minW = math.min(minDesktopPipWidth, maxW);
  final minH = math.min(minDesktopPipHeight, maxH);

  var width = math.min(desired.width, maxW);
  var height = width / aspectRatio;
  if (height > maxH) {
    height = maxH;
    width = height * aspectRatio;
  }

  if (width < minW) {
    width = minW;
    height = width / aspectRatio;
    if (height > maxH) {
      height = maxH;
      width = height * aspectRatio;
    }
  }
  if (height < minH) {
    height = minH;
    width = height * aspectRatio;
    if (width > maxW) {
      width = maxW;
      height = width / aspectRatio;
    }
  }

  return Size(width, height);
}

Size _clampSizeToDisplay(
  Size size,
  Size minSize,
  DesktopDisplayWorkArea? display,
) {
  final maxWidth = display?.logicalSize.width ?? double.infinity;
  final maxHeight = display?.logicalSize.height ?? double.infinity;
  final effectiveMinWidth = math.min(minSize.width, maxWidth);
  final effectiveMinHeight = math.min(minSize.height, maxHeight);
  return Size(
    size.width.clamp(effectiveMinWidth, maxWidth).toDouble(),
    size.height.clamp(effectiveMinHeight, maxHeight).toDouble(),
  );
}

Offset _clampPositionToDisplay(
  Offset position,
  Size logicalSize,
  DesktopDisplayWorkArea display,
) {
  final work = display.bounds;
  final width = logicalSize.width * display.scaleFactor;
  final height = logicalSize.height * display.scaleFactor;

  final maxX = math.max(work.left, work.right - width);
  final maxY = math.max(work.top, work.bottom - height);

  return Offset(
    position.dx.clamp(work.left, maxX).toDouble(),
    position.dy.clamp(work.top, maxY).toDouble(),
  );
}

bool _isTopDragStripReachable(
  Offset position,
  Size logicalSize,
  List<DesktopDisplayWorkArea> displays,
) {
  final stripHeightLogical = math.min(logicalSize.height, _dragStripHeight);
  final requiredWidthLogical = math.min(
    logicalSize.width * 0.5,
    _minVisibleDragWidth,
  );
  final requiredHeightLogical = math.min(
    stripHeightLogical,
    _minVisibleDragHeight,
  );

  for (final display in displays) {
    final strip = Rect.fromLTWH(
      position.dx,
      position.dy,
      logicalSize.width * display.scaleFactor,
      stripHeightLogical * display.scaleFactor,
    );
    final overlap = strip.intersect(display.bounds);
    if (overlap.width >= requiredWidthLogical * display.scaleFactor &&
        overlap.height >= requiredHeightLogical * display.scaleFactor) {
      return true;
    }
  }
  return false;
}

DesktopDisplayWorkArea? _findBestIntersectingDisplay(
  Offset position,
  Size logicalSize,
  List<DesktopDisplayWorkArea> displays,
) {
  DesktopDisplayWorkArea? best;
  double bestArea = 0;

  for (final display in displays) {
    final rect = display.windowRectFor(position, logicalSize);
    final overlap = rect.intersect(display.bounds);
    if (overlap.width <= 0 || overlap.height <= 0) continue;
    final area = overlap.width * overlap.height;
    if (area > bestArea) {
      bestArea = area;
      best = display;
    }
  }
  return best;
}

DesktopDisplayWorkArea _findNearestDisplay(
  Offset position,
  Size logicalSize,
  List<DesktopDisplayWorkArea> displays,
) {
  var nearest = displays.first;
  var bestDistanceSq = double.infinity;

  for (final display in displays) {
    final topCenter = Offset(
      position.dx + (logicalSize.width * display.scaleFactor) / 2,
      position.dy,
    );
    final clampedX =
        topCenter.dx.clamp(display.bounds.left, display.bounds.right);
    final clampedY =
        topCenter.dy.clamp(display.bounds.top, display.bounds.bottom);
    final dx = topCenter.dx - clampedX;
    final dy = topCenter.dy - clampedY;
    final distanceSq = dx * dx + dy * dy;
    if (distanceSq < bestDistanceSq) {
      bestDistanceSq = distanceSq;
      nearest = display;
    }
  }
  return nearest;
}

List<DesktopDisplayWorkArea> _filterValidDisplays(
  List<DesktopDisplayWorkArea> displays,
) {
  return [
    for (final d in displays)
      if (d.bounds.width > 0 &&
          d.bounds.height > 0 &&
          d.bounds.left.isFinite &&
          d.bounds.top.isFinite &&
          d.bounds.right.isFinite &&
          d.bounds.bottom.isFinite &&
          d.scaleFactor.isFinite &&
          d.scaleFactor > 0)
        d,
  ];
}

double? _asDouble(Object? value) => value is num ? value.toDouble() : null;

double? _validFinite(double? value) =>
    (value != null && value.isFinite) ? value : null;

double? _validPositive(double? value) =>
    (value != null && value.isFinite && value > 0) ? value : null;
