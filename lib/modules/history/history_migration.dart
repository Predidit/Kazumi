import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';

/// A v1 download had one slot per episode number. A later replacement or a
/// different road must not inherit the archived position for that slot.
Progress? archivedOfflineProgress(History archive, DownloadEpisode download) {
  if (archive.identityVersion != History.archivedIdentity ||
      archive.entryKind != HistoryEntryKind.offline ||
      download.storageId != null ||
      download.status != DownloadStatus.completed) {
    return null;
  }
  final progress = archive.progresses[download.episodeNumber];
  if (progress == null || progress.road != download.road) return null;
  final completed = download.completedAt;
  if (completed != null &&
      completed.millisecondsSinceEpoch >
          progress.effectiveUpdatedAtMs(archive.lastWatchTime)) {
    return null;
  }
  return progress;
}

/// Only the last episode in v1 has its own page and source. Earlier numeric
/// slots may describe a different season even when the episode numbers agree.
Iterable<History> migrateHistory(History old) sync* {
  if (old.identityVersion != History.legacyIdentity) {
    yield old;
    return;
  }
  final remaining = Map.of(old.progresses);
  final known = old.lastProgress;
  if (known != null &&
      old.episodePageUrl.isNotEmpty &&
      (old.lastSrc.isNotEmpty || old.entryKind == HistoryEntryKind.offline)) {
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
  final latest = remaining.values.fold<Progress?>(
    null,
    (a, b) =>
        a == null ||
            b.effectiveUpdatedAtMs(old.lastWatchTime) >
                a.effectiveUpdatedAtMs(old.lastWatchTime)
        ? b
        : a,
  );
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

Future<void> migrateHistoryBox(Box<History> box) async {
  for (final key in box.keys.toList()) {
    final old = box.get(key);
    if (old == null || old.identityVersion != History.legacyIdentity) continue;
    await importHistory(box, old);
    if (box.get(key)?.identityVersion == History.legacyIdentity) {
      await box.delete(key);
    }
  }
}
