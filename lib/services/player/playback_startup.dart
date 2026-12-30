import 'dart:async';

enum StartupResult { rendered, failed, timedOut, cancelled }

/// Player.open only queues the request. Keep its first outcome even if it
/// arrives before the observer starts waiting or before the widget mounts.
final class PlaybackStartup {
  final _result = Completer<StartupResult>();

  void _finish(StartupResult value) {
    if (!_result.isCompleted) _result.complete(value);
  }

  void cancel() => _finish(StartupResult.cancelled);

  /// Ordinary connection warnings and later segment errors must not
  /// interrupt a stream that has already started.
  bool openError(String message) {
    if (_result.isCompleted) return false;
    if (!message.contains('Failed to open') &&
        !message.contains('Failed to recognize file format')) {
      return false;
    }
    _finish(StartupResult.failed);
    return true;
  }

  Future<StartupResult> wait({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final timer = Timer(timeout, () => _finish(StartupResult.timedOut));
    try {
      return await _result.future;
    } finally {
      timer.cancel();
    }
  }
}

final class PlaybackOpenException implements Exception {
  const PlaybackOpenException({this.timedOut = false});
  final bool timedOut;
}
