import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'package:kazumi/bean/appbar/drag_to_move_bar.dart' show startWindowDrag;
import 'package:kazumi/bean/appbar/window_caption_buttons.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/services/platform/display_mode_service.dart';
import 'package:kazumi/utils/device.dart';

/// App-wide title strip for the frameless window (Windows / Linux).
///
/// It wraps the router from [MaterialApp.builder], i.e. *outside* the
/// Navigator, so no page, dialog, bottom sheet, modal barrier or player
/// overlay can cover it: the window can always be dragged and minimized,
/// maximized/restored or closed.
///
/// In full screen the strip takes no space and slides in when the pointer
/// touches the top edge of the screen.
class DesktopWindowFrame extends StatefulWidget {
  const DesktopWindowFrame({super.key, required this.child});

  final Widget child;

  static const double height = 32;

  /// Whether this frame draws its own title strip on this platform/setup.
  static bool get enabled =>
      isDesktop() && !Platform.isMacOS && !DesktopWindowConfig.showWindowButton;

  @override
  State<DesktopWindowFrame> createState() => _DesktopWindowFrameState();
}

class _DesktopWindowFrameState extends State<DesktopWindowFrame>
    with WindowListener {
  bool _fullScreen = false;
  bool _revealed = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    if (!DesktopWindowFrame.enabled) return;
    windowManager.addListener(this);
    DisplayModeService.desktopFullScreen.addListener(_syncFullScreen);
    // Safety net: window_manager does not emit every full-screen change.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _syncFullScreen());
    _syncFullScreen();
  }

  @override
  void dispose() {
    if (DesktopWindowFrame.enabled) {
      windowManager.removeListener(this);
      DisplayModeService.desktopFullScreen.removeListener(_syncFullScreen);
      _poll?.cancel();
    }
    super.dispose();
  }

  Future<void> _syncFullScreen() async {
    final value = await windowManager.isFullScreen();
    // Share what was observed, so pages (the player) can follow changes
    // made here, e.g. leaving full screen by dragging the strip.
    DisplayModeService.desktopFullScreen.value = value;
    if (mounted && value != _fullScreen) {
      setState(() {
        _fullScreen = value;
        _revealed = false;
      });
    }
  }

  @override
  void onWindowEnterFullScreen() => _syncFullScreen();

  @override
  void onWindowLeaveFullScreen() => _syncFullScreen();

  @override
  void onWindowResize() => _syncFullScreen();

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindowFrame.enabled) return widget.child;

    if (!_fullScreen) {
      return Column(
        children: [
          const _TitleStrip(),
          Expanded(
            // Pages see the area below the strip as their whole window, so
            // sheets sized from MediaQuery do not run under the strip.
            child: LayoutBuilder(builder: (context, constraints) {
              final media = MediaQuery.of(context);
              return MediaQuery(
                data: media.copyWith(
                  size: constraints.biggest,
                  padding: media.padding.copyWith(top: 0),
                  viewPadding: media.viewPadding.copyWith(top: 0),
                ),
                child: widget.child,
              );
            }),
          ),
        ],
      );
    }

    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        // A thin hot zone at the top edge reveals the strip; it only
        // tracks hover, taps still reach the page underneath.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _revealed ? DesktopWindowFrame.height : 4,
          child: MouseRegion(
            opaque: false,
            onEnter: (_) => setState(() => _revealed = true),
            onExit: (_) => setState(() => _revealed = false),
            child: _revealed
                ? const _TitleStrip()
                : const SizedBox.expand(),
          ),
        ),
      ],
    );
  }
}

class _TitleStrip extends StatefulWidget {
  const _TitleStrip();

  @override
  State<_TitleStrip> createState() => _TitleStripState();
}

class _TitleStripState extends State<_TitleStrip> {
  // Double-click is detected from raw pointer-downs rather than a gesture
  // recognizer, so it never loses to the drag gesture.
  DateTime? _lastDown;
  Offset? _lastDownAt;

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons != kPrimaryMouseButton) return;
    final now = DateTime.now();
    final last = _lastDown;
    final lastAt = _lastDownAt;
    if (last != null &&
        lastAt != null &&
        now.difference(last) < const Duration(milliseconds: 450) &&
        (event.position - lastAt).distance < 8) {
      _lastDown = null;
      _toggleMaximize();
      return;
    }
    _lastDown = now;
    _lastDownAt = event.position;
  }

  Future<void> _toggleMaximize() async {
    if (await windowManager.isFullScreen()) {
      await windowManager.setFullScreen(false);
    } else if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainer,
      child: SizedBox(
        height: DesktopWindowFrame.height,
        child: Row(
          children: [
            Expanded(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _onPointerDown,
                child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: startWindowDrag,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      Icon(Icons.play_circle_outline_rounded,
                          size: 16, color: colors.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Kazumi',
                        style: theme.textTheme.labelMedium
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                ),
              ),
            ),
            // No Overlay exists above the Navigator, so no tooltips here.
            const WindowCaptionButtons(
              height: DesktopWindowFrame.height,
              showTooltips: false,
            ),
          ],
        ),
      ),
    );
  }
}
