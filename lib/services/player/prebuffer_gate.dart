import 'dart:async';

import 'package:kazumi/services/logging/logger.dart';
import 'package:media_kit/media_kit.dart';
import 'package:mobx/mobx.dart';

/// Holds playback paused at the start of an online video until [target]
/// seconds are buffered ahead of the start position, then starts playing.
///
/// Only the initial start is gated: a stall in the middle of the video is
/// left to mpv's normal buffering, so the user never waits the full target
/// again after playback has begun.
class PrebufferGate {
  /// Setting value is in seconds; 0 turns the gate off.
  static const int defaultSeconds = 180;

  /// Presets offered in settings (seconds). 0 = off.
  static const List<int> presets = [0, 15, 30, 60, 120, 180, 300, 600];

  /// Give up waiting when the buffer has not grown for this long but at
  /// least [_minStallStart] is already buffered.
  static const Duration _stallTimeout = Duration(seconds: 20);
  static const Duration _minStallStart = Duration(seconds: 5);

  final _active = Observable(false);
  final _target = Observable(Duration.zero);
  final _ahead = Observable(Duration.zero);
  final _bytesPerSecond = Observable<double?>(null);

  /// Whether playback is currently being held for pre-buffering.
  bool get active => _active.value;
  Duration get target => _target.value;

  /// Seconds of media buffered ahead of the start position.
  Duration get ahead => _ahead.value;

  /// Current network read speed reported by mpv, when available.
  double? get bytesPerSecond => _bytesPerSecond.value;

  double get progress => target <= Duration.zero
      ? 1
      : (ahead.inMilliseconds / target.inMilliseconds).clamp(0.0, 1.0);

  Player? _player;
  bool _autoPlay = true;
  Timer? _ticker;
  StreamSubscription<bool>? _playingSub;
  Duration _lastBuffer = Duration.zero;
  DateTime _lastGrowth = DateTime.now();
  bool _starting = false;

  /// Starts holding [player] (opened paused at [start]) until [target] is
  /// buffered. When [autoPlay] is false the gate only shows progress and
  /// leaves starting playback to the user.
  void start(
    Player player, {
    required Duration target,
    required Duration start,
    required bool autoPlay,
  }) {
    cancel();
    _player = player;
    _autoPlay = autoPlay;
    _starting = false;
    _lastBuffer = Duration.zero;
    _lastGrowth = DateTime.now();
    runInAction(() {
      _target.value = target;
      _ahead.value = Duration.zero;
      _bytesPerSecond.value = null;
      _active.value = true;
    });
    // The user pressing play (or a sync-play command) ends the wait.
    _playingSub = player.stream.playing.listen((playing) {
      if (playing && active && !_starting) _finish(play: false);
    });
    _ticker = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _tick(start),
    );
    KazumiLogger().i('PrebufferGate: holding playback for ${target.inSeconds}s');
  }

  /// Starts playback now, whatever has been buffered.
  void skip() => _finish(play: true);

  /// Stops gating without touching playback (player replaced or disposed).
  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_playingSub?.cancel());
    _playingSub = null;
    _player = null;
    if (_active.value) runInAction(() => _active.value = false);
  }

  Future<void> _tick(Duration start) async {
    final player = _player;
    if (player == null || !active) return;
    final PlayerState state;
    try {
      state = player.state;
    } catch (_) {
      return;
    }
    final buffer = state.buffer;
    final position = state.position > start ? state.position : start;
    final ahead = buffer > position ? buffer - position : Duration.zero;
    final now = DateTime.now();
    if (buffer > _lastBuffer) {
      _lastBuffer = buffer;
      _lastGrowth = now;
    }
    double? speed;
    try {
      final raw = await (player.platform as NativePlayer)
          .getProperty('cache-speed');
      speed = double.tryParse(raw);
    } catch (_) {}
    if (!identical(player, _player) || !active) return;
    runInAction(() {
      _ahead.value = ahead;
      _bytesPerSecond.value = speed;
    });

    final duration = state.duration;
    final reachedEnd = duration > Duration.zero &&
        buffer >= duration - const Duration(seconds: 1);
    final stalled = now.difference(_lastGrowth) > _stallTimeout &&
        ahead >= _minStallStart;
    if (ahead >= target || reachedEnd || state.completed || stalled) {
      if (stalled) {
        KazumiLogger().w(
            'PrebufferGate: buffer stopped growing at ${ahead.inSeconds}s, starting');
      }
      _finish(play: _autoPlay);
    }
  }

  void _finish({required bool play}) {
    final player = _player;
    _starting = true;
    cancel();
    if (play && player != null) {
      unawaited(player.play().catchError((Object e) {
        KazumiLogger().w('PrebufferGate: failed to start playback', error: e);
      }));
    }
  }
}

/// "3 分钟" / "45 秒" / "关闭".
String formatPrebufferSeconds(int seconds) {
  if (seconds <= 0) return '关闭';
  if (seconds % 60 == 0) return '${seconds ~/ 60} 分钟';
  if (seconds > 60) return '${seconds ~/ 60} 分 ${seconds % 60} 秒';
  return '$seconds 秒';
}
