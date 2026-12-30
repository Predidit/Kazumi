import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

const Size defaultDesktopWindowSize = Size(1280, 860);
const Size defaultLowResDesktopWindowSize = Size(840, 600);
const Size minDesktopWindowSize = Size(480, 360);

const double defaultDesktopPipWidth = 480;
const double minDesktopPipWidth = 240;
const double minDesktopPipHeight = 135;

class DesktopWindowState {
  const DesktopWindowState({
    required this.width,
    required this.height,
    this.isMaximized = false,
  });

  final double width;
  final double height;
  final bool isMaximized;

  Size get size => Size(width, height);

  DesktopWindowState copyWith({
    double? width,
    double? height,
    bool? isMaximized,
  }) {
    return DesktopWindowState(
      width: width ?? this.width,
      height: height ?? this.height,
      isMaximized: isMaximized ?? this.isMaximized,
    );
  }

  String toJsonString() {
    return jsonEncode(<String, Object>{
      'width': width,
      'height': height,
      'isMaximized': isMaximized,
    });
  }

  static DesktopWindowState? tryParse(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final width = _validPositive(_asDouble(decoded['width']));
      final height = _validPositive(_asDouble(decoded['height']));
      if (width == null || height == null) return null;
      return DesktopWindowState(
        width: width,
        height: height,
        isMaximized: decoded['isMaximized'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}

Size defaultMainWindowSizeFor({required bool lowResolution}) =>
    lowResolution ? defaultLowResDesktopWindowSize : defaultDesktopWindowSize;

DesktopWindowState resolveRestoredWindowState({
  required DesktopWindowState? saved,
  required Size defaultSize,
  Size? maxWorkAreaSize,
  Size minSize = minDesktopWindowSize,
}) {
  final target = saved?.size ?? defaultSize;
  final clamped = clampWindowSize(
    target,
    minSize: minSize,
    maxWorkAreaSize: maxWorkAreaSize,
  );
  return DesktopWindowState(
    width: clamped.width,
    height: clamped.height,
    isMaximized: saved?.isMaximized ?? false,
  );
}

Size clampWindowSize(
  Size size, {
  Size minSize = minDesktopWindowSize,
  Size? maxWorkAreaSize,
}) {
  final maxW = _validPositive(maxWorkAreaSize?.width) ?? double.infinity;
  final maxH = _validPositive(maxWorkAreaSize?.height) ?? double.infinity;
  final effMinW = math.min(minSize.width, maxW);
  final effMinH = math.min(minSize.height, maxH);
  return Size(
    size.width.clamp(effMinW, maxW).toDouble(),
    size.height.clamp(effMinH, maxH).toDouble(),
  );
}

Size resolvePipWindowSize({
  required double aspectRatio,
  double? desiredWidth,
  Size? maxWorkAreaSize,
}) {
  final ratio = _validPositive(aspectRatio) ?? (16 / 9);
  final maxW = _validPositive(maxWorkAreaSize?.width) ?? double.infinity;
  final maxH = _validPositive(maxWorkAreaSize?.height) ?? double.infinity;
  final minW = math.min(minDesktopPipWidth, maxW);
  final minH = math.min(minDesktopPipHeight, maxH);

  var width = math.min(_validPositive(desiredWidth) ?? defaultDesktopPipWidth, maxW);
  var height = width / ratio;
  if (height > maxH) {
    height = maxH;
    width = height * ratio;
  }
  if (width < minW) {
    width = minW;
    height = width / ratio;
    if (height > maxH) {
      height = maxH;
      width = height * ratio;
    }
  }
  if (height < minH) {
    height = minH;
    width = height * ratio;
    if (width > maxW) {
      width = maxW;
      height = width / ratio;
    }
  }
  return Size(width, height);
}

class DesktopDisplayMetrics {
  const DesktopDisplayMetrics({
    required this.physicalBounds,
    required this.logicalWorkArea,
  });

  // Normalize Windows work areas back to shared physical pixels because
  // screen_retriever scales per monitor while window_manager uses window DPR.
  factory DesktopDisplayMetrics.fromScreenMetrics({
    required Size size,
    Offset? visiblePosition,
    Size? visibleSize,
    double? scaleFactor,
    required bool isWindows,
  }) {
    final origin = visiblePosition ?? Offset.zero;
    final workSize = visibleSize ?? size;
    final scale = isWindows ? (_validPositive(scaleFactor) ?? 1.0) : 1.0;
    return DesktopDisplayMetrics(
      physicalBounds: Rect.fromLTWH(
        origin.dx * scale,
        origin.dy * scale,
        workSize.width * scale,
        workSize.height * scale,
      ),
      logicalWorkArea: workSize,
    );
  }

  final Rect physicalBounds;
  final Size logicalWorkArea;
}

Size? selectDisplayWorkAreaSize({
  required Rect wmBounds,
  required List<DesktopDisplayMetrics> displays,
  required bool isWindows,
  double windowDevicePixelRatio = 1.0,
}) {
  if (wmBounds.width <= 0 || wmBounds.height <= 0 || displays.isEmpty) {
    return null;
  }
  final dpr = isWindows ? (_validPositive(windowDevicePixelRatio) ?? 1.0) : 1.0;
  final windowRect = Rect.fromLTWH(
    wmBounds.left * dpr,
    wmBounds.top * dpr,
    wmBounds.width * dpr,
    wmBounds.height * dpr,
  );

  Size? bestWorkArea;
  double bestArea = 0;
  for (final display in displays) {
    final overlap = windowRect.intersect(display.physicalBounds);
    if (overlap.width <= 0 || overlap.height <= 0) continue;
    final area = overlap.width * overlap.height;
    if (area > bestArea) {
      bestArea = area;
      bestWorkArea = display.logicalWorkArea;
    }
  }
  return bestWorkArea;
}

double? _asDouble(Object? value) => value is num ? value.toDouble() : null;

double? _validPositive(double? value) =>
    (value != null && value.isFinite && value > 0) ? value : null;
