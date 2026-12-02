import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'package:kazumi/services/platform/display_mode_service.dart';
import 'package:kazumi/utils/device.dart';

DateTime _lastWindowDrag = DateTime.fromMillisecondsSinceEpoch(0);

/// Starts moving the window from a drag gesture.
///
/// Windows ignores SC_MOVE (what [WindowManager.startDragging] sends) for a
/// maximized window, and a full-screen window should come out of full screen
/// rather than slide away. So the window is first restored under the cursor,
/// keeping the cursor at the same relative spot, and then the move starts,
/// like dragging a native title bar.
///
/// If the button is let go before the move starts (a click with a small
/// jiggle can already count as a mouse drag), the move is not started:
/// SC_MOVE without a held button leaves the window following the mouse until
/// the next click, which then gets swallowed.
Future<void> startWindowDrag(DragStartDetails details) async {
  if (!isDesktop()) return;
  final now = DateTime.now();
  if (now.difference(_lastWindowDrag) < const Duration(milliseconds: 300)) {
    return;
  }
  _lastWindowDrag = now;

  var released = false;
  void watch(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      released = true;
    }
  }

  // Registered before the first await, so no release can slip past.
  GestureBinding.instance.pointerRouter.addGlobalRoute(watch);
  try {
    final fullScreen = await windowManager.isFullScreen();
    final maximized = !fullScreen && await windowManager.isMaximized();
    if ((fullScreen || maximized) && !released) {
      final before = await windowManager.getBounds();
      // Window-relative: the whole Flutter view, title strip included.
      final grab = details.globalPosition;
      final ratio =
          before.width > 0 ? (grab.dx / before.width).clamp(0.0, 1.0) : 0.5;
      final cursor = before.topLeft + grab;
      if (fullScreen) {
        await windowManager.setFullScreen(false);
        DisplayModeService.desktopFullScreen.value = false;
      }
      // Leaving full screen can land back in the maximized state.
      if (await windowManager.isMaximized()) {
        await windowManager.unmaximize();
      }
      final after = await windowManager.getBounds();
      final dy = grab.dy.clamp(0.0, after.height - 8);
      await windowManager.setPosition(Offset(
        cursor.dx - after.width * ratio,
        cursor.dy - dy,
      ));
    }
  } finally {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(watch);
  }
  if (!released) {
    await windowManager.startDragging();
  }
}

/// A widget for drag to move window.
///
/// When you have hidden the title bar, you can add this widget to move the window position.
///
/// {@tool snippet}
///
/// The sample creates a red box, drag the box to move the window.
///
/// ```dart
/// DragToMoveArea(
///   child: Container(
///     width: 300,
///     height: 32,
///     color: Colors.red,
///   ),
/// )
/// ```
/// {@end-tool}
class DragToMoveArea extends StatelessWidget {
  const DragToMoveArea({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: isDesktop() ? startWindowDrag : null,
      child: child,
    );
  }
}
