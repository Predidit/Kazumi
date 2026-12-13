import 'package:flutter/widgets.dart';

/// Reports a completed swipe that starts at the leading screen edge.
///
/// The video page uses this on iOS because the framework back gesture is
/// unavailable while explicit fullscreen owns a local history entry (the
/// route then handles pops internally to leave fullscreen first), and the
/// player surface gestures can win the arena over the framework gesture in
/// the embedded layout. The caller decides what a completed swipe does.
class EdgeSwipeBackDetector extends StatefulWidget {
  const EdgeSwipeBackDetector({super.key, required this.onSwipeBack});

  final VoidCallback onSwipeBack;

  /// Distance in the back direction that always completes the swipe.
  static const double triggerDistance = 48;

  /// Faster flicks complete from a shorter distance.
  static const double flickVelocity = 300;
  static const double flickMinDistance = 24;

  @override
  State<EdgeSwipeBackDetector> createState() => _EdgeSwipeBackDetectorState();
}

class _EdgeSwipeBackDetectorState extends State<EdgeSwipeBackDetector> {
  double _backDistance = 0;

  double _toBackDirection(double dx) =>
      Directionality.of(context) == TextDirection.rtl ? -dx : dx;

  void _reset() => _backDistance = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Translucent with no child, like the framework back gesture strip:
      // the detector sees pointers in its area without blocking the widgets
      // below it (back button, player gestures) from hit testing.
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _reset(),
      onHorizontalDragUpdate: (details) {
        _backDistance += _toBackDirection(details.delta.dx);
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity;
        final flicked =
            velocity != null &&
            _toBackDirection(velocity) > EdgeSwipeBackDetector.flickVelocity &&
            _backDistance > EdgeSwipeBackDetector.flickMinDistance;
        if (flicked || _backDistance > EdgeSwipeBackDetector.triggerDistance) {
          widget.onSwipeBack();
        }
        _reset();
      },
      onHorizontalDragCancel: _reset,
    );
  }
}
