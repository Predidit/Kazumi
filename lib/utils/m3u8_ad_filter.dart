import 'package:kazumi/utils/m3u8_parser.dart';

class M3u8AdFilter {
  /// Filter ad segments from a media playlist.
  /// Mimics FFmpeg hls_ad_filter behavior using discontinuity groups.
  static List<M3u8Segment> filterAds(List<M3u8Segment> segments) {
    if (segments.isEmpty) return segments;

    // Group segments by discontinuityGroup
    final groups = <int, List<M3u8Segment>>{};
    for (final seg in segments) {
      groups.putIfAbsent(seg.discontinuityGroup, () => []);
      groups[seg.discontinuityGroup]!.add(seg);
    }

    // Only one group means no ads detected
    if (groups.length <= 1) return segments;

    // Calculate total duration per group
    final groupDurations = <int, double>{};
    for (final entry in groups.entries) {
      groupDurations[entry.key] = entry.value.fold<double>(
        0.0,
        (sum, seg) => sum + seg.duration,
      );
    }

    // Find the longest group as the "main content" reference
    double maxDuration = 0;
    for (final d in groupDurations.values) {
      if (d > maxDuration) maxDuration = d;
    }

    // Identify ad groups
    const shortDuration = 30.0;
    final adGroups = <int>{};
    final sortedKeys = groups.keys.toList()..sort();

    for (final groupId in sortedKeys) {
      final groupDuration = groupDurations[groupId]!;

      // Skip the main content group
      if (groupDuration == maxDuration) continue;

      bool isAd = false;

      // Short segments relative to main content (< 30%)
      if (groupDuration < maxDuration * 0.3) {
        isAd = true;
      }

      // First or last group with short duration (< 30s)
      if ((groupId == sortedKeys.first || groupId == sortedKeys.last) &&
          groupDuration < shortDuration) {
        isAd = true;
      }

      // Very short segments (< 10s) are almost certainly ads
      if (groupDuration < 10.0) {
        isAd = true;
      }

      if (isAd) {
        adGroups.add(groupId);
      }
    }

    if (adGroups.isEmpty) return segments;

    // Remove ad segments
    final kept = segments
        .where((seg) => !adGroups.contains(seg.discontinuityGroup))
        .toList();
    // A missing child's duration is only an estimate. Only skip an isolated
    // short break with retained media on both sides. Otherwise the remaining
    // clips could be the ads themselves, so let the downloader stop.
    for (final id in adGroups) {
      final group = groups[id]!;
      if (!group.any((s) => s.isNestedPlaylist)) continue;
      if (group.length != 1 ||
          group.single.duration >= shortDuration ||
          maxDuration < shortDuration ||
          kept.isEmpty ||
          id <= kept.first.discontinuityGroup ||
          id >= kept.last.discontinuityGroup) {
        return segments;
      }
    }
    return kept;
  }

  /// Calculate the new target duration after filtering
  static double calculateTargetDuration(List<M3u8Segment> segments) {
    if (segments.isEmpty) return 0;
    double maxSegDuration = 0;
    for (final seg in segments) {
      if (seg.duration > maxSegDuration) {
        maxSegDuration = seg.duration;
      }
    }
    return maxSegDuration;
  }
}
