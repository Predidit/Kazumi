import 'dart:async';

/// One probe per source and search, always for the first visible result.
typedef ProbeTarget = ({String name, String keyword, String src});

enum ProbeMode {
  manual(2),
  standard(2),
  batch(8);

  const ProbeMode(this.limit);
  final int limit;
  bool get automatic => this != manual;

  static ProbeMode stored(String value, {ProbeMode fallback = standard}) =>
      switch (value) {
        'standard' => standard,
        'batch' => batch,
        'manual' => manual,
        _ => fallback,
      };
}

enum ProbePhase {
  idle,
  queued,
  playlist,
  resolving,
  starting,
  ready,
  failed,
  stopped,
}

final class ProbeState {
  const ProbeState(
    this.phase, {
    this.road,
    this.previous,
    this.elapsed,
    this.roadElapsed,
    this.problem,
    this.page,
    this.finishedAt,
  });
  final ProbePhase phase;
  final int? road;
  final int? previous;

  /// End-to-end from playlist request, excluding time spent in the queue.
  final Duration? elapsed;

  /// Time spent on the alternate road, excluding any previous attempt.
  final Duration? roadElapsed;
  final String? problem;
  final String? page;
  final DateTime? finishedAt;

  bool get finished =>
      phase == ProbePhase.idle ||
      phase == ProbePhase.ready ||
      phase == ProbePhase.failed ||
      phase == ProbePhase.stopped;

  String? freshPage(DateTime now) {
    final at = finishedAt;
    if (phase != ProbePhase.ready ||
        at == null ||
        now.isBefore(at) ||
        now.difference(at) >= const Duration(minutes: 2)) {
      return null;
    }
    return page;
  }

  String get label {
    String duration(Duration value) {
      final ms = value.inMilliseconds;
      return ms < 1000 ? '$ms ms' : '${(ms / 1000).toStringAsFixed(1)} 秒';
    }

    final time = elapsed == null ? '' : ' · ${duration(elapsed!)}';
    final line = road == null
        ? ''
        : previous == null
        ? '线路 ${road! + 1} · '
        : '线路 ${previous! + 1} → ${road! + 1} · ';
    final text = switch (phase) {
      ProbePhase.idle => '未测速',
      ProbePhase.queued => '排队中',
      ProbePhase.playlist => '获取播放列表…',
      ProbePhase.resolving => '解析中…',
      ProbePhase.starting => '等待首帧…',
      ProbePhase.ready => '首帧',
      ProbePhase.failed => problem ?? '测速失败',
      ProbePhase.stopped => '已停止',
    };
    if (previous != null && roadElapsed != null && elapsed != null) {
      return '$line$text · ${duration(roadElapsed!)} · 总计 ${duration(elapsed!)}';
    }
    return '$line$text$time';
  }
}

abstract interface class ProbeTask {
  Future<ProbeState> run(void Function(ProbeState) update);

  /// Completes when the resources used by [run] have been released.
  Future<void> get drained;
  void cancel();
}

class _Entry {
  ProbeState state = const ProbeState(ProbePhase.queued);
  ProbeTask? task;
}

/// Owned by a single sheet. Queued work has no webview or player, and a
/// replaced entry can never publish to a new search, even for the same URL.
final class SourceProbeQueue {
  SourceProbeQueue(
    this._create,
    this._changed, {
    ProbeMode mode = ProbeMode.standard,
  }) : _mode = mode,
       _limit = mode.limit;
  final ProbeTask Function(ProbeTarget) _create;
  final void Function() _changed;
  ProbeMode _mode;
  int _limit;
  ProbeMode get mode => _mode;
  int get queued =>
      _entries.values.where((e) => e.state.phase == ProbePhase.queued).length;
  final _entries = <ProbeTarget, _Entry>{};
  int _active = 0;
  bool _closed = false;
  bool _paused = false;
  bool get paused => _paused;
  bool get busy => _entries.values.any((e) => !e.state.finished);
  int get measured => _entries.values
      .where(
        (e) =>
            e.state.phase == ProbePhase.ready ||
            e.state.phase == ProbePhase.failed,
      )
      .length;
  int get ready =>
      _entries.values.where((e) => e.state.phase == ProbePhase.ready).length;
  int get length => _entries.length;
  ProbeState? operator [](ProbeTarget key) => _entries[key]?.state;

  void sync(Iterable<ProbeTarget> targets) {
    if (_closed) return;
    final wanted = targets.toSet();
    for (final key in _entries.keys.toList()) {
      if (!wanted.contains(key)) _entries.remove(key)?.task?.cancel();
    }
    for (final key in wanted) {
      _entries.putIfAbsent(key, () {
        final e = _Entry();
        if (!_mode.automatic) {
          e.state = const ProbeState(ProbePhase.idle);
        } else if (_paused) {
          e.state = const ProbeState(ProbePhase.stopped);
        }
        return e;
      });
    }
    if (!_paused && busy) scheduleMicrotask(_pump);
  }

  void _pump() {
    if (_closed || _paused) return;
    for (final item in _entries.entries.toList()) {
      if (_active >= _limit) break;
      final entry = item.value;
      if (entry.task != null || entry.state.finished) continue;
      _active++;
      unawaited(_run(item.key, entry));
    }
  }

  Future<void> _run(ProbeTarget key, _Entry entry) async {
    void publish(ProbeState state) {
      if (_closed ||
          _paused ||
          _entries[key] != entry ||
          entry.state.finished) {
        return;
      }
      entry.state = state;
      _changed();
    }

    try {
      final task = entry.task = _create(key);
      publish(const ProbeState(ProbePhase.playlist));
      publish(await task.run(publish));
    } catch (_) {
      publish(const ProbeState(ProbePhase.failed));
    } finally {
      try {
        await entry.task?.drained;
      } finally {
        entry.task = null;
        _active--;
        scheduleMicrotask(_pump);
      }
    }
  }

  void stop() {
    if (_closed || _paused) return;
    _paused = true;
    for (final entry in _entries.values) {
      if (!entry.state.finished) {
        entry.state = const ProbeState(ProbePhase.stopped);
        entry.task?.cancel();
      }
    }
    _changed();
  }

  // An explicit mobile action covers only the selected entries. In
  // particular, later search results never inherit consent to use data.
  void startOne(ProbeTarget key) {
    final entry = _entries[key];
    if (_closed || _mode.automatic || entry == null || !entry.state.finished) {
      return;
    }
    if (!busy) _limit = _mode.limit;
    _paused = false;
    _entries[key] = _Entry();
    scheduleMicrotask(_pump);
    _changed();
  }

  void restart({ProbeMode? once}) {
    if (_closed || (!_mode.automatic && once == null)) return;
    _limit = (once ?? _mode).limit;
    _paused = false;
    for (final key in _entries.keys.toList()) {
      _entries[key]!.task?.cancel();
      _entries[key] = _Entry();
    }
    scheduleMicrotask(_pump);
    _changed();
  }

  // When switching to batch, lift the limit immediately, without restarting
  // pending media or repeating already measured sources.
  void changeMode(ProbeMode mode) {
    if (_closed) return;
    _mode = mode;
    _limit = mode.limit;
    _paused = false;
    for (final key in _entries.keys.toList()) {
      final entry = _entries[key]!;
      if (!mode.automatic && !entry.state.finished) {
        entry.task?.cancel();
        _entries[key] = _Entry()..state = const ProbeState(ProbePhase.idle);
      } else if (mode.automatic &&
          (entry.state.phase == ProbePhase.idle ||
              entry.state.phase == ProbePhase.stopped)) {
        _entries[key] = _Entry();
      }
    }
    if (mode.automatic) scheduleMicrotask(_pump);
    _changed();
  }

  // Measurements and tested playback hints are valid only on their network.
  // Preserve explicit Stop (including lifecycle stops) across a handover.
  void changeNetwork(ProbeMode mode) {
    if (_closed) return;
    final keys = _entries.keys.toList();
    _clear();
    _mode = mode;
    _limit = mode.limit;
    sync(keys);
    _changed();
  }

  void _clear() {
    for (final e in _entries.values) {
      e.task?.cancel();
    }
    _entries.clear();
  }

  void dispose() {
    _closed = true;
    _clear();
  }
}
