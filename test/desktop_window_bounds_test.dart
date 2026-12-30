import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/platform/desktop_window_bounds.dart';

void main() {
  const primary1080p = DesktopDisplayWorkArea(
    bounds: Rect.fromLTWH(0, 0, 1920, 1040),
  );
  const leftMonitor = DesktopDisplayWorkArea(
    bounds: Rect.fromLTWH(-1920, 0, 1920, 1040),
  );

  group('DesktopWindowBounds serialization', () {
    test('round-trips full bounds and maximized flag', () {
      const bounds = DesktopWindowBounds(
        width: 1400,
        height: 900,
        x: 120,
        y: 80,
        isMaximized: true,
      );

      final parsed = DesktopWindowBounds.tryParse(bounds.toJsonString());
      expect(parsed, isNotNull);
      expect(parsed!.width, 1400);
      expect(parsed.height, 900);
      expect(parsed.x, 120);
      expect(parsed.y, 80);
      expect(parsed.isMaximized, isTrue);
    });

    test('rejects invalid payloads and drops incomplete coordinates', () {
      expect(DesktopWindowBounds.tryParse(''), isNull);
      expect(DesktopWindowBounds.tryParse('not-json'), isNull);
      expect(DesktopWindowBounds.tryParse('{"width":0,"height":600}'), isNull);
      expect(
        DesktopWindowBounds.tryParse('{"width":-100,"height":600}'),
        isNull,
      );

      final partial = DesktopWindowBounds.tryParse(
        '{"width":1000,"height":700,"x":100}',
      );
      expect(partial, isNotNull);
      expect(partial!.size, const Size(1000, 700));
      expect(partial.position, isNull);
    });

    test('round-trips and validates DesktopPipWindowBounds', () {
      const pip = DesktopPipWindowBounds(width: 560, x: 1200, y: 600);
      final parsed = DesktopPipWindowBounds.tryParse(pip.toJsonString());

      expect(parsed, isNotNull);
      expect(parsed!.width, 560);
      expect(parsed.position, const Offset(1200, 600));
      expect(DesktopPipWindowBounds.tryParse('{"width":0}'), isNull);
    });
  });

  group('Windows mixed-DPI coordinate mapping', () {
    test('converts Windows display metrics to shared physical space', () {
      final monitor2 = DesktopDisplayWorkArea.fromMetrics(
        size: const Size(1920, 1080),
        visiblePosition: const Offset(960, 0),
        visibleSize: const Size(1920, 1040),
        scaleFactor: 2.0,
        isWindows: true,
      );

      expect(monitor2.bounds, const Rect.fromLTWH(1920, 0, 3840, 2080));
      expect(monitor2.scaleFactor, 2.0);
      expect(monitor2.logicalSize, const Size(1920, 1040));
    });

    test('preserves logical coordinates on non-Windows platforms', () {
      final display = DesktopDisplayWorkArea.fromMetrics(
        size: const Size(1728, 1117),
        visiblePosition: const Offset(0, 38),
        visibleSize: const Size(1728, 1079),
        scaleFactor: 2.0,
        isWindows: false,
      );

      expect(display.bounds, const Rect.fromLTWH(0, 38, 1728, 1079));
      expect(display.scaleFactor, 1.0);
    });

    test('converts window_manager bounds across mixed-DPI Windows displays',
        () {
      // Saved on a 200% secondary monitor at physical (2120, 200).
      final saved = fromWindowManagerBounds(
        const Rect.fromLTWH(1060, 100, 1280, 860),
        isWindows: true,
        windowDevicePixelRatio: 2.0,
      );
      expect(saved.position, const Offset(2120, 200));
      expect(saved.size, const Size(1280, 860));

      final monitor2 = DesktopDisplayWorkArea.fromMetrics(
        size: const Size(1920, 1080),
        visiblePosition: const Offset(960, 0),
        visibleSize: const Size(1920, 1040),
        scaleFactor: 2.0,
        isWindows: true,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: [primary1080p, monitor2],
      );
      expect(resolved.center, isFalse);
      expect(resolved.wasAdjusted, isFalse);
      expect(resolved.position, const Offset(2120, 200));
      expect(resolved.size, const Size(1280, 860));

      // Restored at startup while window starts on 100% primary monitor.
      final wmPos = toWindowManagerPosition(
        resolved.position!,
        isWindows: true,
        windowDevicePixelRatio: 1.0,
      );
      expect(wmPos, const Offset(2120, 200));
    });
  });

  group('resolveRestoredWindowBounds', () {
    test('returns centered default size when nothing is saved', () {
      final resolved = resolveRestoredWindowBounds(
        saved: null,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );

      expect(resolved.size, defaultDesktopWindowSize);
      expect(resolved.position, isNull);
      expect(resolved.center, isTrue);
      expect(resolved.isMaximized, isFalse);
    });

    test('preserves valid position and maximized state', () {
      const saved = DesktopWindowBounds(
        width: 1100,
        height: 750,
        x: 200,
        y: 120,
        isMaximized: true,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );

      expect(resolved.size, const Size(1100, 750));
      expect(resolved.position, const Offset(200, 120));
      expect(resolved.center, isFalse);
      expect(resolved.isMaximized, isTrue);
      expect(resolved.wasAdjusted, isFalse);
    });

    test('allows slight edge overhang when top drag strip remains reachable',
        () {
      // Windows snapped frames report a small negative left offset (~-7px).
      const saved = DesktopWindowBounds(
        width: 1280,
        height: 860,
        x: -7,
        y: 0,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );

      expect(resolved.position, const Offset(-7, 0));
      expect(resolved.wasAdjusted, isFalse);
    });

    test('clamps window back when top drag strip is pushed above screen', () {
      const saved = DesktopWindowBounds(
        width: 1280,
        height: 860,
        x: 200,
        y: -30,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );

      expect(resolved.center, isFalse);
      expect(resolved.wasAdjusted, isTrue);
      expect(resolved.position, const Offset(200, 0));
    });

    test('falls back to centered when saved position is completely off-screen',
        () {
      // Mimics Windows minimized (-32000, -32000) or an unplugged monitor.
      const saved = DesktopWindowBounds(
        width: 1100,
        height: 750,
        x: -32000,
        y: -32000,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );

      expect(resolved.size, const Size(1100, 750));
      expect(resolved.position, isNull);
      expect(resolved.center, isTrue);
      expect(resolved.wasAdjusted, isTrue);
    });

    test('restores on negative-coordinate secondary monitor and recovers when unplugged',
        () {
      const saved = DesktopWindowBounds(
        width: 1200,
        height: 800,
        x: -1600,
        y: 100,
      );

      final connected = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p, leftMonitor],
      );
      expect(connected.center, isFalse);
      expect(connected.position, const Offset(-1600, 100));
      expect(connected.wasAdjusted, isFalse);

      final unplugged = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [primary1080p],
      );
      expect(unplugged.center, isTrue);
      expect(unplugged.position, isNull);
      expect(unplugged.wasAdjusted, isTrue);
    });

    test('clamps oversized windows and tiny work areas without throwing', () {
      const smallDisplay = DesktopDisplayWorkArea(
        bounds: Rect.fromLTWH(0, 0, 400, 300),
      );
      const saved = DesktopWindowBounds(
        width: 1600,
        height: 1000,
        x: 50,
        y: 50,
      );

      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [smallDisplay],
      );

      expect(resolved.size, const Size(400, 300));
      expect(resolved.position, Offset.zero);
      expect(resolved.wasAdjusted, isTrue);
    });

    test('falls back to centered when display list is empty', () {
      const saved = DesktopWindowBounds(
        width: 1000,
        height: 700,
        x: 100,
        y: 100,
      );
      final resolved = resolveRestoredWindowBounds(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        displays: const [],
      );

      expect(resolved.size, const Size(1000, 700));
      expect(resolved.center, isTrue);
      expect(resolved.position, isNull);
      expect(resolved.wasAdjusted, isTrue);
    });
  });

  group('rescueMovedWindowPosition', () {
    test('returns null when top drag strip is reachable', () {
      final rescued = rescueMovedWindowPosition(
        position: const Offset(100, 80),
        size: const Size(1280, 860),
        displays: const [primary1080p],
      );

      expect(rescued, isNull);
    });

    test('clamps back into nearest display when dragged off-screen', () {
      final aboveTop = rescueMovedWindowPosition(
        position: const Offset(300, -120),
        size: const Size(1280, 860),
        displays: const [primary1080p],
      );
      expect(aboveTop, const Offset(300, 0));

      final farRight = rescueMovedWindowPosition(
        position: const Offset(5000, 200),
        size: const Size(1280, 860),
        displays: const [primary1080p],
      );
      expect(farRight, const Offset(640, 180));
    });
  });

  group('resolvePipWindowBounds', () {
    test('restores saved PiP width and valid position while keeping ratio', () {
      const savedPip = DesktopPipWindowBounds(width: 640, x: 1200, y: 600);
      final resolved = resolvePipWindowBounds(
        aspectRatio: 16 / 9,
        displays: const [primary1080p],
        saved: savedPip,
      );

      expect(resolved.size.width, closeTo(640, 0.01));
      expect(resolved.size.height, closeTo(360, 0.01));
      expect(resolved.position, const Offset(1200, 600));
      expect(resolved.wasAdjusted, isFalse);
    });

    test('fits vertical aspect ratio inside work area without distortion', () {
      const smallDisplay = DesktopDisplayWorkArea(
        bounds: Rect.fromLTWH(0, 0, 1280, 720),
      );
      final resolved = resolvePipWindowBounds(
        aspectRatio: 9 / 16,
        displays: const [smallDisplay],
      );

      expect(resolved.size.height, closeTo(720, 0.01));
      expect(resolved.size.width, closeTo(405, 0.01));
    });

    test('drops completely off-screen saved PiP position', () {
      const savedPip = DesktopPipWindowBounds(width: 480, x: 4000, y: 4000);
      final resolved = resolvePipWindowBounds(
        aspectRatio: 16 / 9,
        displays: const [primary1080p],
        saved: savedPip,
      );

      expect(resolved.size.width, closeTo(480, 0.01));
      expect(resolved.position, isNull);
      expect(resolved.wasAdjusted, isTrue);
    });
  });
}
