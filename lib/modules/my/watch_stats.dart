import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';

typedef WatchedDay = ({DateTime date, int episodes});

final class WatchStats {
  const WatchStats({
    this.watchedEpisodeCount = 0,
    this.watchedBangumiCount = 0,
    this.downloadTaskCount = 0,
    this.week = const [],
  });

  final int watchedEpisodeCount;
  final int watchedBangumiCount;
  final int downloadTaskCount;

  /// Episodes by the day they were last played, ending today.
  final List<WatchedDay> week;

  @override
  bool operator ==(Object other) =>
      other is WatchStats &&
      other.watchedEpisodeCount == watchedEpisodeCount &&
      other.watchedBangumiCount == watchedBangumiCount &&
      other.downloadTaskCount == downloadTaskCount &&
      listEquals(other.week, week);

  @override
  int get hashCode => Object.hash(
        watchedEpisodeCount,
        watchedBangumiCount,
        downloadTaskCount,
        Object.hashAll(week),
      );

  factory WatchStats.from({
    required List<History> histories,
    required List<DownloadRecord> downloadRecords,
  }) {
    // Deduplicate episodes across rules and online/offline histories.
    final lastPlayed = <(int, int), int>{};
    final watchedBangumiIds = <int>{};
    for (final history in histories) {
      if (history.progresses.isEmpty) continue;
      final bangumiId = history.bangumiItem.id;
      watchedBangumiIds.add(bangumiId);
      for (final MapEntry(key: episode, value: progress)
          in history.progresses.entries) {
        lastPlayed.update(
          (bangumiId, episode),
          (value) => math.max(value, progress.updatedAtMs),
          ifAbsent: () => progress.updatedAtMs,
        );
      }
    }

    final episodesByDay = <DateTime, int>{};
    for (final updatedAtMs in lastPlayed.values) {
      final time = DateTime.fromMillisecondsSinceEpoch(updatedAtMs);
      final date = DateTime(time.year, time.month, time.day);
      episodesByDay[date] = (episodesByDay[date] ?? 0) + 1;
    }
    final now = DateTime.now();

    return WatchStats(
      watchedEpisodeCount: lastPlayed.length,
      watchedBangumiCount: watchedBangumiIds.length,
      // Count every download task, regardless of status.
      downloadTaskCount: downloadRecords.fold(
        0,
        (count, record) => count + record.episodes.length,
      ),
      week: List.generate(7, (index) {
        final date = DateTime(now.year, now.month, now.day - 6 + index);
        return (date: date, episodes: episodesByDay[date] ?? 0);
      }),
    );
  }
}
