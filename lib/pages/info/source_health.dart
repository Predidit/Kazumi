import 'package:flutter/material.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/services/video_source/video_speed_probe.dart';

/// Recommendation tier of a source. Once its video has been speed-tested
/// the tier follows how smoothly the video loads; before that it follows
/// whether the search returned results and how fast it answered.
enum SourceTier {
  best('推荐', 3),
  good('良好', 2),
  slow('较慢', 1),
  videoFailed('视频失败', 0),
  testing('测试中', 0),
  verify('需验证', 0),
  unavailable('不可用', 0);

  const SourceTier(this.label, this.stars);

  final String label;

  /// 0–3 filled stars shown next to the label.
  final int stars;

  /// Sort order in the source list (lower first).
  int get rank => index;

  bool get isPlayable => this == best || this == good || this == slow;

  /// Collected into the folded "无结果 / 不可用" group.
  bool get isHidden => this == unavailable;

  /// Response time thresholds for the tiers, in milliseconds.
  static const int bestWithinMs = 1500;
  static const int goodWithinMs = 4000;

  static SourceTier of({
    required PluginSearchStatus status,
    required int resultCount,
    int? latencyMs,
    VideoProbeResult? video,
  }) {
    switch (status) {
      case PluginSearchStatus.pending:
        return testing;
      case PluginSearchStatus.captcha:
        return verify;
      case PluginSearchStatus.error:
      case PluginSearchStatus.noResult:
        return unavailable;
      case PluginSearchStatus.success:
        if (resultCount == 0) return unavailable;
        switch (video?.grade) {
          case VideoGrade.fast:
            return best;
          case VideoGrade.ok:
            return good;
          case VideoGrade.slow:
            return slow;
          case VideoGrade.failed:
            return videoFailed;
          case null:
            break;
        }
        final ms = latencyMs ?? goodWithinMs;
        if (ms <= bestWithinMs) return best;
        if (ms <= goodWithinMs) return good;
        return slow;
    }
  }

  Color color(ColorScheme colors) => switch (this) {
        best => const Color(0xFF2E7D32),
        good => const Color(0xFF7CB342),
        slow => const Color(0xFFF9A825),
        videoFailed => colors.error,
        verify => const Color(0xFF1E88E5),
        testing => colors.outline,
        unavailable => colors.outline,
      };
}

/// Short connection text, e.g. "320 ms", "超时", "403".
String formatLatency(int? ms) {
  if (ms == null) return '';
  if (ms < 1000) return '$ms ms';
  return '${(ms / 1000).toStringAsFixed(1)} s';
}

/// A small colored dot with a soft halo, used as the connection light.
class SourceStatusDot extends StatelessWidget {
  const SourceStatusDot({super.key, required this.tier, this.size = 10});

  final SourceTier tier;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = tier.color(Theme.of(context).colorScheme);
    if (tier == SourceTier.testing) {
      return SizedBox(
        width: size,
        height: size,
        child: CircularProgressIndicator(strokeWidth: 1.6, color: color),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: tier.isPlayable
            ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 4)]
            : null,
      ),
    );
  }
}

/// "推荐 ★★★" style badge.
class SourceTierBadge extends StatelessWidget {
  const SourceTierBadge({super.key, required this.tier});

  final SourceTier tier;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = tier.color(theme.colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tier.label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (tier.isPlayable) ...[
            const SizedBox(width: 3),
            for (var i = 0; i < 3; i++)
              Icon(
                i < tier.stars ? Icons.star_rounded : Icons.star_border_rounded,
                size: 11,
                color: color,
              ),
          ],
        ],
      ),
    );
  }
}

/// One source's test outcome.
class SourceHealth {
  const SourceHealth({
    required this.name,
    required this.tier,
    required this.resultCount,
    this.latencyMs,
    this.video,
  });

  final String name;
  final SourceTier tier;
  final int resultCount;
  final int? latencyMs;
  final VideoProbeResult? video;

  int get sortMs => sourceSortMs(video, latencyMs);
}

/// Sort key (smaller first): measured video download speed, fastest
/// first; sources without a video result follow by search latency.
int sourceSortMs(VideoProbeResult? video, int? latencyMs) {
  if (video?.grade != null && video!.grade != VideoGrade.failed) {
    final kbPerSecond = ((video.bytesPerSecond ?? 0) / 1024).round();
    return (1 << 28) - kbPerSecond.clamp(0, (1 << 28) - 1);
  }
  return (latencyMs ?? 1 << 29) + (1 << 29);
}

/// Order of the groups in the list, best first.
int _bucket(SourceTier tier, int sortMs) {
  if (tier.isPlayable) return sortMs < 1 << 29 ? 0 : 1; // video-tested first
  return switch (tier) {
    SourceTier.videoFailed => 2,
    SourceTier.testing => 3,
    SourceTier.verify => 4,
    _ => 5,
  };
}

/// Sources whose video loaded are ordered purely by download speed;
/// untested ones follow by search tier and latency.
int compareSourceHealth(
  ({SourceTier tier, int sortMs, int order}) a,
  ({SourceTier tier, int sortMs, int order}) b,
) {
  final byBucket =
      _bucket(a.tier, a.sortMs).compareTo(_bucket(b.tier, b.sortMs));
  if (byBucket != 0) return byBucket;
  if (_bucket(a.tier, a.sortMs) == 1) {
    final byTier = a.tier.rank.compareTo(b.tier.rank);
    if (byTier != 0) return byTier;
  }
  if (a.tier.isPlayable) {
    final byTime = a.sortMs.compareTo(b.sortMs);
    if (byTime != 0) return byTime;
  }
  return a.order.compareTo(b.order);
}

/// Snapshot of all sources for the current bangumi, sorted best first.
class SourceHealthSummary {
  SourceHealthSummary._(this.sources);

  /// [order] is the configured plugin order, used to break ties.
  factory SourceHealthSummary.from({
    required List<String> order,
    required Map<String, PluginSearchStatus> status,
    required Map<String, int> latency,
    required Iterable<PluginSearchResponse> responses,
    Map<String, VideoProbeResult> video = const {},
  }) {
    final counts = <String, Set<String>>{};
    for (final response in responses) {
      final seen = counts.putIfAbsent(response.pluginName, () => <String>{});
      for (final item in response.data) {
        seen.add(item.src);
      }
    }
    final list = <SourceHealth>[
      for (final name in order)
        SourceHealth(
          name: name,
          resultCount: counts[name]?.length ?? 0,
          latencyMs: latency[name],
          video: video[name],
          tier: SourceTier.of(
            status: status[name] ?? PluginSearchStatus.pending,
            resultCount: counts[name]?.length ?? 0,
            latencyMs: latency[name],
            video: video[name],
          ),
        ),
    ];
    final position = {for (var i = 0; i < order.length; i++) order[i]: i};
    list.sort((a, b) => compareSourceHealth(
          (tier: a.tier, sortMs: a.sortMs, order: position[a.name]!),
          (tier: b.tier, sortMs: b.sortMs, order: position[b.name]!),
        ));
    return SourceHealthSummary._(list);
  }

  final List<SourceHealth> sources;

  int get total => sources.length;
  int get testing =>
      sources.where((s) => s.tier == SourceTier.testing).length;
  int get playable => sources.where((s) => s.tier.isPlayable).length;
  int get unavailable => sources.where((s) => s.tier.isHidden).length;
  int get videoTested =>
      sources.where((s) => s.video?.grade != null).length;
  bool get isVideoTesting =>
      sources.any((s) => s.video?.isRunning ?? false);
  bool get isTesting => testing > 0;

  /// Best playable source, or null when none has results yet.
  SourceHealth? get best {
    for (final s in sources) {
      if (s.tier.isPlayable) return s;
    }
    return null;
  }
}

/// 推荐指数 (1–5) from the measured video download speed.
int downloadSpeedStars(double bytesPerSecond) {
  const mb = 1024 * 1024;
  if (bytesPerSecond >= 8 * mb) return 5;
  if (bytesPerSecond >= 4 * mb) return 4;
  if (bytesPerSecond >= 1.5 * mb) return 3;
  if (bytesPerSecond >= 0.5 * mb) return 2;
  return 1;
}

/// "★★★★☆ 6.2 MB/s", "视频失败", "测速中" or "未测速".
String recommendationLabel(VideoProbeResult? video) {
  if (video == null) return '未测速';
  if (video.isRunning) return '测速中';
  if (video.grade == VideoGrade.failed) return '视频失败';
  final bps = video.bytesPerSecond;
  if (bps == null || bps <= 0) return '未测速';
  final stars = downloadSpeedStars(bps);
  return '${'★' * stars}${'☆' * (5 - stars)} ${formatSpeed(bps)}';
}
