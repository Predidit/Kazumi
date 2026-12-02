import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';

import 'package:kazumi/services/player/prebuffer_gate.dart' show PrebufferGate;

/// Card shown over the video while the start of playback is held for
/// pre-buffering: progress ring, seconds buffered, speed, and a skip button.
class PrebufferOverlay extends StatelessWidget {
  const PrebufferOverlay({super.key, required this.gate});

  final PrebufferGate gate;

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  static String _speed(double? bytesPerSecond) {
    if (bytesPerSecond == null || bytesPerSecond <= 0) return '';
    final mb = bytesPerSecond / (1024 * 1024);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB/s';
    return '${(bytesPerSecond / 1024).toStringAsFixed(0)} KB/s';
  }

  @override
  Widget build(BuildContext context) {
    return Observer(builder: (context) {
      if (!gate.active) return const SizedBox.shrink();
      final ahead = gate.ahead.inSeconds;
      final target = gate.target.inSeconds;
      final speed = _speed(gate.bytesPerSecond);
      final textTheme = Theme.of(context).textTheme;
      return Center(
        child: Material(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 56,
                  height: 56,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox.expand(
                        child: CircularProgressIndicator(
                          value: gate.progress,
                          strokeWidth: 4,
                          backgroundColor: Colors.white24,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${(gate.progress * 100).round()}%',
                        style: textTheme.labelMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '预缓冲中 ${_clock(ahead)} / ${_clock(target)}',
                  style: textTheme.titleSmall?.copyWith(color: Colors.white),
                ),
                if (speed.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '下载速度 $speed',
                    style:
                        textTheme.bodySmall?.copyWith(color: Colors.white70),
                  ),
                ],
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: gate.skip,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('立即播放'),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
