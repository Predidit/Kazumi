import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/platform/desktop_window_state.dart';

void main() {
  group('DesktopWindowState serialization', () {
    test('round-trips valid size and maximized state', () {
      const state = DesktopWindowState(
        width: 1440,
        height: 900,
        isMaximized: true,
      );
      final parsed = DesktopWindowState.tryParse(state.toJsonString());
      expect(parsed, isNotNull);
      expect(parsed!.size, const Size(1440, 900));
      expect(parsed.isMaximized, isTrue);
    });

    test('rejects invalid or non-positive payloads', () {
      expect(DesktopWindowState.tryParse(''), isNull);
      expect(DesktopWindowState.tryParse('not-json'), isNull);
      expect(DesktopWindowState.tryParse('{"width":0,"height":600}'), isNull);
      expect(
        DesktopWindowState.tryParse('{"width":-100,"height":600}'),
        isNull,
      );
    });
  });

  group('resolveRestoredWindowState', () {
    test('falls back to default size when nothing is saved', () {
      final resolved = resolveRestoredWindowState(
        saved: null,
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: const Size(1920, 1040),
      );
      expect(resolved.size, defaultDesktopWindowSize);
      expect(resolved.isMaximized, isFalse);
    });

    test('restores saved size and maximized flag within work area', () {
      const saved = DesktopWindowState(
        width: 1100,
        height: 750,
        isMaximized: true,
      );
      final resolved = resolveRestoredWindowState(
        saved: saved,
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: const Size(1920, 1040),
      );
      expect(resolved.size, const Size(1100, 750));
      expect(resolved.isMaximized, isTrue);
    });

    test('clamps oversized and undersized states safely', () {
      final oversized = resolveRestoredWindowState(
        saved: const DesktopWindowState(width: 2560, height: 1440),
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: const Size(1366, 728),
      );
      expect(oversized.size, const Size(1366, 728));

      final undersized = resolveRestoredWindowState(
        saved: const DesktopWindowState(width: 100, height: 100),
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: const Size(1920, 1040),
      );
      expect(undersized.size, minDesktopWindowSize);

      final tinyScreen = resolveRestoredWindowState(
        saved: const DesktopWindowState(width: 1280, height: 860),
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: const Size(400, 300),
      );
      expect(tinyScreen.size, const Size(400, 300));
    });
  });

  group('resolvePipWindowSize', () {
    test('preserves aspect ratio and fits inside work area', () {
      final standard = resolvePipWindowSize(
        aspectRatio: 16 / 9,
        maxWorkAreaSize: const Size(1920, 1040),
      );
      expect(standard.width, closeTo(480, 0.01));
      expect(standard.height, closeTo(270, 0.01));

      final vertical = resolvePipWindowSize(
        aspectRatio: 9 / 16,
        maxWorkAreaSize: const Size(1280, 720),
      );
      expect(vertical.height, closeTo(720, 0.01));
      expect(vertical.width, closeTo(405, 0.01));

      final ultrawide = resolvePipWindowSize(
        aspectRatio: 21 / 9,
        desiredWidth: 240,
        maxWorkAreaSize: const Size(1920, 1040),
      );
      expect(ultrawide.height, closeTo(minDesktopPipHeight, 0.01));
      expect(ultrawide.width, closeTo(minDesktopPipHeight * 21 / 9, 0.01));
    });
  });

  group('selectDisplayWorkAreaSize', () {
    test('uses larger external monitor work area instead of smaller primary',
        () {
      final primary = DesktopDisplayMetrics.fromScreenMetrics(
        size: const Size(1440, 900),
        visiblePosition: Offset.zero,
        visibleSize: const Size(1440, 860),
        isWindows: false,
      );
      final external = DesktopDisplayMetrics.fromScreenMetrics(
        size: const Size(2560, 1440),
        visiblePosition: const Offset(1440, 0),
        visibleSize: const Size(2560, 1400),
        isWindows: false,
      );

      final workArea = selectDisplayWorkAreaSize(
        wmBounds: const Rect.fromLTWH(1600, 40, 2200, 1300),
        displays: [primary, external],
        isWindows: false,
      );
      expect(workArea, const Size(2560, 1400));

      final restored = resolveRestoredWindowState(
        saved: const DesktopWindowState(width: 2200, height: 1300),
        defaultSize: defaultDesktopWindowSize,
        maxWorkAreaSize: workArea,
      );
      expect(restored.size, const Size(2200, 1300));
    });

    test('matches mixed-DPI Windows displays using physical coordinates', () {
      final primary100 = DesktopDisplayMetrics.fromScreenMetrics(
        size: const Size(1920, 1080),
        visiblePosition: Offset.zero,
        visibleSize: const Size(1920, 1040),
        scaleFactor: 1.0,
        isWindows: true,
      );
      final secondary200 = DesktopDisplayMetrics.fromScreenMetrics(
        size: const Size(1920, 1080),
        visiblePosition: const Offset(960, 0),
        visibleSize: const Size(1920, 1040),
        scaleFactor: 2.0,
        isWindows: true,
      );

      final onPrimary = selectDisplayWorkAreaSize(
        wmBounds: const Rect.fromLTWH(320, 90, 1280, 860),
        displays: [primary100, secondary200],
        isWindows: true,
        windowDevicePixelRatio: 1.0,
      );
      expect(onPrimary, const Size(1920, 1040));

      final offScreen = selectDisplayWorkAreaSize(
        wmBounds: const Rect.fromLTWH(-32000, -32000, 480, 270),
        displays: [primary100, secondary200],
        isWindows: true,
        windowDevicePixelRatio: 1.0,
      );
      expect(offScreen, isNull);
    });
  });
}
