import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/history/history_module.dart';

/// Only the last online episode in v1 has a reliable page. Playing a legacy
/// download without a URL left the previous episode's URL in the offline row.
Iterable<History> migrateHistory(History old) sync* {
  if (old.identityVersion != History.legacyIdentity) {
    yield old;
    return;
  }
  final remaining = Map.of(old.progresses);
  final known = old.lastProgress;
  if (known != null &&
      old.episodePageUrl.isNotEmpty &&
      old.lastSrc.isNotEmpty &&
      HistoryEntryKind.normalize(old.entryKind) == HistoryEntryKind.online) {
    final scoped = History(
      old.bangumiItem,
      old.lastWatchEpisode,
      old.adapterName,
      old.lastWatchTime,
      old.lastSrc,
      old.lastWatchEpisodeName,
      entryKind: old.entryKind,
      episodePageUrl: old.episodePageUrl,
      identityVersion: History.sourceIdentity,
    );
    scoped.progresses[scoped.progressKey(known.episode, old.episodePageUrl)] =
        known;
    yield scoped;
    remaining.remove(old.lastWatchEpisode);
    if (remaining.isEmpty) return;
  }
  Progress? latest = remaining[old.lastWatchEpisode];
  for (final progress in remaining.values) {
    if (latest == null ||
        progress.effectiveUpdatedAtMs(old.lastWatchTime) >
            latest.effectiveUpdatedAtMs(old.lastWatchTime)) {
      latest = progress;
    }
  }
  final number = latest?.episode ?? old.lastWatchEpisode;
  yield History(
    old.bangumiItem,
    number,
    old.adapterName,
    DateTime.fromMillisecondsSinceEpoch(
      latest?.effectiveUpdatedAtMs(old.lastWatchTime) ??
          old.lastWatchTime.millisecondsSinceEpoch,
    ),
    old.lastSrc,
    number == old.lastWatchEpisode ? old.lastWatchEpisodeName : '',
    entryKind: old.entryKind,
    identityVersion: History.archivedIdentity,
  )..progresses = remaining;
}

/// The destination may already exist after interruption or backup import.
Future<void> importHistory(Box<History> box, History old) async {
  for (final incoming in migrateHistory(old)) {
    final saved = box.get(incoming.key);
    if (saved == null || saved.identityVersion == History.legacyIdentity) {
      await box.put(incoming.key, incoming);
      continue;
    }
    final newer = saved.lastWatchTime.isBefore(incoming.lastWatchTime)
        ? incoming
        : saved;
    final older = identical(newer, saved) ? incoming : saved;
    for (final slot in older.progresses.entries) {
      final existing = newer.progresses[slot.key];
      if (existing == null ||
          existing.effectiveUpdatedAtMs(newer.lastWatchTime) <
              slot.value.effectiveUpdatedAtMs(older.lastWatchTime)) {
        newer.progresses[slot.key] = slot.value;
      }
    }
    await box.put(newer.key, newer);
  }
}
