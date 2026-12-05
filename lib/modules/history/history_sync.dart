import 'dart:convert';
import 'dart:math';

import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/roads/source_entry.dart';
import 'package:kazumi/modules/history/history_migration.dart';
import 'package:kazumi/modules/history/history_module.dart';

enum HistorySyncOp {
  upsertProgress('upsertProgress'),
  upsertWatchState('upsertWatchState'),
  deleteHistory('deleteHistory'),
  clearAll('clearAll');

  const HistorySyncOp(this.value);

  final String value;

  static HistorySyncOp fromValue(String value) {
    return HistorySyncOp.values.firstWhere(
      (op) => op.value == value,
      orElse: () => throw FormatException('Unknown history sync op: $value'),
    );
  }
}

class HistorySyncDevice {
  static String generateDeviceId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20),
    ].join('-');
  }
}

class HistorySyncEvent {
  const HistorySyncEvent({
    required this.eventId,
    required this.deviceId,
    required this.seq,
    required this.op,
    required this.updatedAt,
    this.entityKey,
    this.identityVersion = History.legacyIdentity,
    this.entrySource,
    this.sourceTitle,
    this.bangumiItem,
    this.adapterName,
    this.episode,
    this.road,
    this.progressMs,
    this.lastSrc,
    this.downloadRecordKey,
    this.lastWatchEpisodeName,
    this.entryKind,
    this.episodePageUrl,
    this.carriesWatchState = false,
  });

  final String eventId;
  final String deviceId;
  final int seq;
  final HistorySyncOp op;
  final int updatedAt;
  final String? entityKey;
  final int identityVersion;
  final String? entrySource;
  final String? sourceTitle;
  Object get progressKey =>
      identityVersion >= History.sourceIdentity &&
          (episodePageUrl ?? '').isNotEmpty
      ? 'page:$episodePageUrl'
      : episode!;
  final BangumiItem? bangumiItem;
  final String? adapterName;
  final int? episode;
  final int? road;
  final int? progressMs;
  final String? lastSrc;
  // A progress-only event needs its download group without carrying watch state.
  final String? downloadRecordKey;
  String get source => entrySource ?? downloadRecordKey ?? lastSrc ?? '';
  final String? lastWatchEpisodeName;
  final String? entryKind;
  final String? episodePageUrl;
  final bool carriesWatchState;

  String get version => HistorySyncVersion.of(
        updatedAt: updatedAt,
        eventId: eventId,
      );

  factory HistorySyncEvent.upsertProgress({
    required String deviceId,
    required int seq,
    required History history,
    required int episode,
    required int road,
    required int progressMs,
    required int updatedAt,
  }) {
    return HistorySyncEvent(
      eventId: '$deviceId:$seq',
      deviceId: deviceId,
      seq: seq,
      op: HistorySyncOp.upsertProgress,
      updatedAt: updatedAt,
      entityKey: history.key,
      identityVersion: history.identityVersion,
      entrySource: history.lastSrc,
      sourceTitle: history.sourceTitle,
      bangumiItem: history.bangumiItem,
      adapterName: history.adapterName,
      episode: episode,
      road: road,
      progressMs: progressMs,
      downloadRecordKey:
          history.entryKind == HistoryEntryKind.offline &&
              SourceEntry.isKey(history.lastSrc)
          ? history.lastSrc
          : null,
      entryKind: history.entryKind,
      episodePageUrl: history.episodePageUrl,
    );
  }

  factory HistorySyncEvent.upsertWatchState({
    required String deviceId,
    required int seq,
    required History history,
    required int episode,
    required int updatedAt,
  }) {
    return HistorySyncEvent(
      eventId: '$deviceId:$seq',
      deviceId: deviceId,
      seq: seq,
      op: HistorySyncOp.upsertWatchState,
      updatedAt: updatedAt,
      entityKey: history.key,
      identityVersion: history.identityVersion,
      entrySource: history.lastSrc,
      sourceTitle: history.sourceTitle,
      bangumiItem: history.bangumiItem,
      adapterName: history.adapterName,
      episode: episode,
      lastSrc: history.lastSrc,
      lastWatchEpisodeName: history.lastWatchEpisodeName,
      entryKind: history.entryKind,
      episodePageUrl: history.episodePageUrl,
      carriesWatchState: true,
    );
  }

  /// Materialize a snapshot row as independently versioned watch/position events.
  static Iterable<HistorySyncEvent> fromHistory(
    History history, {
    String? watchVersion,
    String? Function(Object slot, Progress progress)? progressVersion,
  }) sync* {
    final time = history.lastWatchTime.millisecondsSinceEpoch;
    for (final entry in history.progresses.entries) {
      final progress = entry.value;
      final version = progressVersion?.call(entry.key, progress);
      final clock = version == null ? null : HistorySyncVersion.parse(version);
      yield HistorySyncEvent(
        eventId: clock?.eventId ?? '!local-state:${history.key}:${entry.key}',
        updatedAt:
            clock?.updatedAt ??
            progress.effectiveUpdatedAtMs(history.lastWatchTime),
        deviceId: 'local-state',
        seq: 0,
        op: HistorySyncOp.upsertProgress,
        entityKey: history.key,
        bangumiItem: history.bangumiItem,
        adapterName: history.adapterName,
        entryKind: history.entryKind,
        identityVersion: history.identityVersion,
        entrySource: history.lastSrc,
        sourceTitle: history.sourceTitle,
        episode: progress.episode,
        road: progress.road,
        progressMs: progress.progress.inMilliseconds,
        episodePageUrl: history.usesPages
            ? History.pageForSlot(entry.key)
            : history.episodePageUrl,
      );
    }
    final clock = watchVersion == null
        ? null
        : HistorySyncVersion.parse(watchVersion);
    yield HistorySyncEvent(
      eventId: clock?.eventId ?? '!local-state:${history.key}:watch-state',
      updatedAt: clock?.updatedAt ?? time,
      deviceId: 'local-state',
      seq: 0,
      op: HistorySyncOp.upsertWatchState,
      entityKey: history.key,
      bangumiItem: history.bangumiItem,
      adapterName: history.adapterName,
      entryKind: history.entryKind,
      identityVersion: history.identityVersion,
      entrySource: history.lastSrc,
      sourceTitle: history.sourceTitle,
      lastSrc: history.lastSrc,
      episode: history.lastWatchEpisode,
      episodePageUrl: history.episodePageUrl,
      lastWatchEpisodeName: history.lastWatchEpisodeName,
      carriesWatchState: true,
    );
  }

  factory HistorySyncEvent.deleteHistory({
    required String deviceId,
    required int seq,
    required String entityKey,
    required int updatedAt,
  }) {
    return HistorySyncEvent(
      eventId: '$deviceId:$seq',
      deviceId: deviceId,
      seq: seq,
      op: HistorySyncOp.deleteHistory,
      updatedAt: updatedAt,
      entityKey: entityKey,
    );
  }

  factory HistorySyncEvent.clearAll({
    required String deviceId,
    required int seq,
    required int updatedAt,
  }) {
    return HistorySyncEvent(
      eventId: '$deviceId:$seq',
      deviceId: deviceId,
      seq: seq,
      op: HistorySyncOp.clearAll,
      updatedAt: updatedAt,
    );
  }

  factory HistorySyncEvent.fromJson(Map<String, dynamic> json) {
    return HistorySyncEvent(
      eventId: json['eventId'] as String,
      deviceId: json['deviceId'] as String,
      seq: (json['seq'] as num).toInt(),
      op: HistorySyncOp.fromValue(json['op'] as String),
      updatedAt: (json['updatedAt'] as num).toInt(),
      entityKey: json['entityKey'] as String?,
      identityVersion:
          (json['identityVersion'] as num?)?.toInt() ?? History.legacyIdentity,
      entrySource: json['entrySource'] as String?,
      sourceTitle: json['sourceTitle'] as String?,
      bangumiItem: json['bangumiItem'] == null
          ? null
          : HistorySyncCodec.bangumiItemFromJson(
              Map<String, dynamic>.from(json['bangumiItem'] as Map),
            ),
      adapterName: json['adapterName'] as String?,
      episode: (json['episode'] as num?)?.toInt(),
      road: (json['road'] as num?)?.toInt(),
      progressMs: (json['progressMs'] as num?)?.toInt(),
      lastSrc: json['lastSrc'] as String?,
      downloadRecordKey: json['downloadRecordKey'] as String?,
      lastWatchEpisodeName: json['lastWatchEpisodeName'] as String?,
      entryKind: json['entryKind'] as String?,
      episodePageUrl: json['episodePageUrl'] as String?,
      carriesWatchState: (json['carriesWatchState'] as bool?) ??
          (json.containsKey('lastSrc') ||
              json.containsKey('lastWatchEpisodeName')),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'eventId': eventId,
      'deviceId': deviceId,
      'seq': seq,
      'op': op.value,
      'updatedAt': updatedAt,
      if (entityKey != null) 'entityKey': entityKey,
      'identityVersion': identityVersion,
      if (entrySource != null) 'entrySource': entrySource,
      if (sourceTitle != null) 'sourceTitle': sourceTitle,
      if (bangumiItem != null)
        'bangumiItem': HistorySyncCodec.bangumiItemToJson(bangumiItem!),
      if (adapterName != null) 'adapterName': adapterName,
      if (episode != null) 'episode': episode,
      if (road != null) 'road': road,
      if (progressMs != null) 'progressMs': progressMs,
      if (lastSrc != null) 'lastSrc': lastSrc,
      if (downloadRecordKey != null) 'downloadRecordKey': downloadRecordKey,
      if (lastWatchEpisodeName != null)
        'lastWatchEpisodeName': lastWatchEpisodeName,
      if (entryKind != null) 'entryKind': entryKind,
      if (episodePageUrl != null) 'episodePageUrl': episodePageUrl,
      if (carriesWatchState) 'carriesWatchState': carriesWatchState,
    };
  }
}

class HistorySyncSnapshot {
  const HistorySyncSnapshot({
    required this.generatedAt,
    required this.histories,
    required this.itemVersions,
    required this.progressVersions,
    required this.deletedVersions,
    this.clearVersion,
  });

  final int generatedAt;
  final List<History> histories;
  final Map<String, String> itemVersions;
  final Map<String, Map<Object, String>> progressVersions;
  final Map<String, String> deletedVersions;
  final String? clearVersion;

  factory HistorySyncSnapshot.empty() {
    return HistorySyncSnapshot(
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      histories: const [],
      itemVersions: const {},
      progressVersions: const {},
      deletedVersions: const {},
    );
  }

  factory HistorySyncSnapshot.fromHistories(List<History> histories) {
    final itemVersions = <String, String>{};
    final progressVersions = <String, Map<Object, String>>{};
    for (final history in histories) {
      history.entryKind = HistoryEntryKind.normalize(history.entryKind);
      final version = HistorySyncVersion.of(
        updatedAt: history.lastWatchTime.millisecondsSinceEpoch,
        eventId: 'local-import:${history.key}',
      );
      itemVersions[history.key] = version;
      progressVersions[history.key] = {
        for (final entry in history.progresses.entries)
          entry.key: HistorySyncVersion.of(
            updatedAt: entry.value.effectiveUpdatedAtMs(history.lastWatchTime),
            eventId: 'local-import:${history.key}:${entry.key}',
          ),
      };
    }
    return HistorySyncSnapshot(
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      histories: histories,
      itemVersions: itemVersions,
      progressVersions: progressVersions,
      deletedVersions: const {},
    );
  }

  factory HistorySyncSnapshot.fromJson(Map<String, dynamic> json) {
    final histories = ((json['histories'] as List?) ?? const [])
        .map((item) => HistorySyncCodec.historyFromJson(
              Map<String, dynamic>.from(item as Map),
            ))
        .toList();
    final keyMap = {
      for (final history in histories) history.key: history.key,
      for (final history in histories)
        if (history.identityVersion == History.legacyIdentity &&
            history.entryKind == HistoryEntryKind.online)
          History.legacyKey(history.adapterName, history.bangumiItem):
              history.key,
    };
    String canonicalSnapshotKey(String key) => keyMap[key] ?? key;
    final progressJson = Map<String, dynamic>.from(
      (json['progressVersions'] as Map?) ?? const {},
    );
    final itemVersions = Map<String, String>.from(
      (json['itemVersions'] as Map?) ?? const {},
    );
    final progressVersions = {
      for (final entry in progressJson.entries)
        entry.key: (Map<String, dynamic>.from(entry.value as Map)).map(
          (episode, version) =>
              MapEntry(int.tryParse(episode) ?? episode, '$version'),
        ),
    };
    final deletedVersions = Map<String, String>.from(
      (json['deletedVersions'] as Map?) ?? const {},
    );
    return HistorySyncSnapshot(
      generatedAt: (json['generatedAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      histories: histories,
      itemVersions: HistorySyncState._canonicalizeVersionMap(
        itemVersions,
        canonicalSnapshotKey,
      ),
      progressVersions: HistorySyncState._canonicalizeProgressVersionMap(
        progressVersions,
        canonicalSnapshotKey,
      ),
      deletedVersions: HistorySyncState._canonicalizeVersionMap(
        deletedVersions,
        canonicalSnapshotKey,
      ),
      clearVersion: json['clearVersion'] as String?,
    );
  }

  /// Keep original event clocks when replaying an offline device or retrying
  /// an upgrade. Import time must never override a newer watch or deletion.
  HistorySyncSnapshot importInto(HistorySyncSnapshot destination) {
    final state = HistorySyncState.fromSnapshot(destination);
    void applyBarrier(HistorySyncOp op, String version, [String? key]) {
      final clock = HistorySyncVersion.parse(version);
      state.apply(
        HistorySyncEvent(
          eventId: clock.eventId,
          updatedAt: clock.updatedAt,
          deviceId: 'import',
          seq: 0,
          op: op,
          entityKey: key,
        ),
      );
    }

    if (clearVersion != null) {
      applyBarrier(HistorySyncOp.clearAll, clearVersion!);
    }
    for (final deletion in deletedVersions.entries) {
      applyBarrier(HistorySyncOp.deleteHistory, deletion.value, deletion.key);
    }
    for (final old in histories) {
      final versions = progressVersions[old.key];
      for (final row in migrateHistory(old)) {
        for (final event in HistorySyncEvent.fromHistory(
          row,
          watchVersion: row.lastWatchEpisode == old.lastWatchEpisode
              ? itemVersions[old.key]
              : null,
          progressVersion: (slot, progress) =>
              versions?[old.usesPages ? slot : progress.episode],
        )) {
          state.apply(event);
        }
      }
    }
    return state.toSnapshot();
  }

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': 2,
      'generatedAt': generatedAt,
      'histories': histories
          .map((history) => HistorySyncCodec.historyToJson(history))
          .toList(),
      'itemVersions': itemVersions,
      'progressVersions': {
        for (final entry in progressVersions.entries)
          entry.key: {
            for (final episodeVersion in entry.value.entries)
              episodeVersion.key.toString(): episodeVersion.value,
          },
      },
      'deletedVersions': deletedVersions,
      if (clearVersion != null) 'clearVersion': clearVersion,
    };
  }
}

class HistorySyncState {
  HistorySyncState._({
    required Map<String, History> histories,
    required Map<String, String> itemVersions,
    required Map<String, Map<Object, String>> progressVersions,
    required Map<String, String> deletedVersions,
    required this.clearVersion,
  }) : histories = Map.of(histories),
       itemVersions = Map.of(itemVersions),
       progressVersions = progressVersions.map(
         (key, value) => MapEntry(key, Map<Object, String>.of(value)),
       ),
       deletedVersions = Map.of(deletedVersions);

  factory HistorySyncState.fromSnapshot(HistorySyncSnapshot snapshot) {
    final histories = <String, History>{};
    final keyMap = <String, String>{};
    for (final history in snapshot.histories) {
      history.entryKind = HistoryEntryKind.normalize(history.entryKind);
      histories[history.key] = history.copy();
      keyMap[history.key] = history.key;
      if (history.identityVersion == History.legacyIdentity &&
          history.entryKind == HistoryEntryKind.online) {
        keyMap[History.legacyKey(history.adapterName, history.bangumiItem)] =
            history.key;
      }
    }
    String canonicalSnapshotKey(String key) => keyMap[key] ?? key;

    return HistorySyncState._(
      histories: histories,
      itemVersions: _canonicalizeVersionMap(
        snapshot.itemVersions,
        canonicalSnapshotKey,
      ),
      progressVersions: _canonicalizeProgressVersionMap(
        snapshot.progressVersions,
        canonicalSnapshotKey,
      ),
      deletedVersions: _canonicalizeVersionMap(
        snapshot.deletedVersions,
        canonicalSnapshotKey,
      ),
      clearVersion: snapshot.clearVersion,
    );
  }

  final Map<String, History> histories;
  final Map<String, String> itemVersions;
  final Map<String, Map<Object, String>> progressVersions;
  final Map<String, String> deletedVersions;
  String? clearVersion;

  void apply(HistorySyncEvent event) {
    switch (event.op) {
      case HistorySyncOp.upsertProgress:
        _applyUpsertProgress(event);
      case HistorySyncOp.upsertWatchState:
        _applyUpsertWatchState(event);
      case HistorySyncOp.deleteHistory:
        _applyDelete(event);
      case HistorySyncOp.clearAll:
        _applyClear(event);
    }
  }

  HistorySyncSnapshot toSnapshot() {
    return HistorySyncSnapshot(
      generatedAt: DateTime.now().millisecondsSinceEpoch,
      histories: histories.values.toList(),
      itemVersions: itemVersions,
      progressVersions: progressVersions,
      deletedVersions: deletedVersions,
      clearVersion: clearVersion,
    );
  }

  void _applyUpsertProgress(HistorySyncEvent event) {
    final bangumiItem = event.bangumiItem;
    final adapterName = event.adapterName;
    final episode = event.episode;
    final road = event.road;
    final progressMs = event.progressMs;
    if (bangumiItem == null ||
        adapterName == null ||
        episode == null ||
        road == null ||
        progressMs == null) {
      throw const FormatException('Invalid upsertProgress history event');
    }
    if (!_isNewerThanClear(event.version)) {
      return;
    }
    final entryKind =
        HistoryEntryKind.normalize(event.entryKind ?? HistoryEntryKind.online);
    final entityKey = History.scopedKey(
      adapterName,
      bangumiItem,
      entryKind,
      source: event.source,
      identityVersion: event.identityVersion,
    );
    final legacyEntityKey = History.legacyKey(adapterName, bangumiItem);
    final oldKey = History.scopedKey(
      adapterName,
      bangumiItem,
      entryKind,
      source: event.source,
    );
    final deletedVersion = _newerVersion(
      deletedVersions[entityKey],
      _newerVersion(
        deletedVersions[oldKey],
        entryKind == HistoryEntryKind.online
            ? deletedVersions[legacyEntityKey]
            : null,
      ),
    );
    if (deletedVersion != null &&
        HistorySyncVersion.compare(event.version, deletedVersion) <= 0) {
      return;
    }

    final current = histories[entityKey] ??
        History(
          bangumiItem,
          episode,
          adapterName,
          DateTime.fromMillisecondsSinceEpoch(event.updatedAt),
          event.source,
          event.lastWatchEpisodeName ?? '',
          entryKind: entryKind,
          identityVersion: event.identityVersion,
          sourceTitle: event.sourceTitle ?? '',
          episodePageUrl: event.episodePageUrl ?? '',
        );

    final episodeVersions = progressVersions.putIfAbsent(entityKey, () => {});
    final slot = event.progressKey;
    final progressVersion = episodeVersions[slot];
    if (progressVersion == null ||
        HistorySyncVersion.compare(event.version, progressVersion) >= 0) {
      current.progresses[slot] = Progress(
        episode,
        road,
        progressMs,
        updatedAtMs: event.updatedAt,
      );
      episodeVersions[slot] = event.version;
    }
    histories[entityKey] = current;
    if (event.identityVersion == History.legacyIdentity) {
      deletedVersions.remove(entityKey);
      if (entryKind == HistoryEntryKind.online) {
        deletedVersions.remove(legacyEntityKey);
      }
    }
    if (_carriesLegacyWatchState(event)) {
      _applyUpsertWatchState(event);
    }
  }

  void _applyUpsertWatchState(HistorySyncEvent event) {
    final bangumiItem = event.bangumiItem;
    final adapterName = event.adapterName;
    final episode = event.episode;
    if (bangumiItem == null || adapterName == null || episode == null) {
      throw const FormatException('Invalid upsertWatchState history event');
    }
    if (!_isNewerThanClear(event.version)) {
      return;
    }
    final entryKind =
        HistoryEntryKind.normalize(event.entryKind ?? HistoryEntryKind.online);
    final entityKey = History.scopedKey(
      adapterName,
      bangumiItem,
      entryKind,
      source: event.source,
      identityVersion: event.identityVersion,
    );
    final legacyEntityKey = History.legacyKey(adapterName, bangumiItem);
    final oldKey = History.scopedKey(
      adapterName,
      bangumiItem,
      entryKind,
      source: event.source,
    );
    final deletedVersion = _newerVersion(
      deletedVersions[entityKey],
      _newerVersion(
        deletedVersions[oldKey],
        entryKind == HistoryEntryKind.online
            ? deletedVersions[legacyEntityKey]
            : null,
      ),
    );
    if (deletedVersion != null &&
        HistorySyncVersion.compare(event.version, deletedVersion) <= 0) {
      return;
    }

    final current = histories[entityKey] ??
        History(
          bangumiItem,
          episode,
          adapterName,
          DateTime.fromMillisecondsSinceEpoch(event.updatedAt),
          event.source,
          event.lastWatchEpisodeName ?? '',
          entryKind: entryKind,
          identityVersion: event.identityVersion,
          sourceTitle: event.sourceTitle ?? '',
          episodePageUrl: event.episodePageUrl ?? '',
        );

    final itemVersion = itemVersions[entityKey];
    if (itemVersion == null ||
        HistorySyncVersion.compare(event.version, itemVersion) >= 0) {
      if ((event.sourceTitle ?? '').isNotEmpty) {
        current.sourceTitle = event.sourceTitle!;
      }
      current.bangumiItem = bangumiItem;
      current.adapterName = adapterName;
      current.lastWatchEpisode = episode;
      current.lastWatchTime =
          DateTime.fromMillisecondsSinceEpoch(event.updatedAt);
      if ((event.lastSrc ?? '').isNotEmpty) {
        current.lastSrc = event.lastSrc!;
      }
      if ((event.lastWatchEpisodeName ?? '').isNotEmpty) {
        current.lastWatchEpisodeName = event.lastWatchEpisodeName!;
      }
      current.entryKind = entryKind;
      if ((event.episodePageUrl ?? '').isNotEmpty) {
        current.episodePageUrl = event.episodePageUrl!;
      }
      itemVersions[entityKey] = event.version;
    }
    histories[entityKey] = current;
    if (event.identityVersion == History.legacyIdentity) {
      deletedVersions.remove(entityKey);
      if (entryKind == HistoryEntryKind.online) {
        deletedVersions.remove(legacyEntityKey);
      }
    }
  }

  void _applyDelete(HistorySyncEvent event) {
    final rawEntityKey = event.entityKey;
    if (rawEntityKey == null || !_isNewerThanClear(event.version)) {
      return;
    }
    final entityKey = _canonicalExistingEntityKey(rawEntityKey);
    _discardOlder(entityKey, event.version);
    // A v1 deletion predates per-source histories. Apply its original clock
    // to all matching migrated rows, regardless of checkpoint arrival order.
    for (final history in histories.values.toList()) {
      if (history.identityVersion == History.legacyIdentity) continue;
      final oldKey = History.scopedKey(
        history.adapterName,
        history.bangumiItem,
        history.entryKind,
        source: history.lastSrc,
      );
      final oldestKey = History.legacyKey(
        history.adapterName,
        history.bangumiItem,
      );
      if (rawEntityKey == oldKey ||
          (history.entryKind == HistoryEntryKind.online &&
              rawEntityKey == oldestKey)) {
        _discardOlder(history.key, event.version);
      }
    }
    final previous = deletedVersions[entityKey];
    if (previous == null || event.version.compareTo(previous) > 0) {
      deletedVersions[entityKey] = event.version;
    }
  }

  void _discardOlder(String key, String version) {
    final history = histories[key];
    if (history == null) return;
    final versions = progressVersions[key];
    if (versions != null) {
      history.progresses.removeWhere(
        (slot, _) => (versions[slot] ?? '').compareTo(version) <= 0,
      );
      versions.removeWhere((_, v) => v.compareTo(version) <= 0);
    }
    if ((itemVersions[key] ?? '').compareTo(version) <= 0 &&
        history.progresses.isEmpty) {
      histories.remove(key);
      itemVersions.remove(key);
      progressVersions.remove(key);
    }
  }

  void _applyClear(HistorySyncEvent event) {
    if (!_isNewerThanClear(event.version)) return;
    for (final key in histories.keys.toList()) {
      _discardOlder(key, event.version);
    }
    deletedVersions.removeWhere((_, v) => v.compareTo(event.version) <= 0);
    clearVersion = event.version;
  }

  bool _isNewerThanClear(String version) {
    final currentClearVersion = clearVersion;
    return currentClearVersion == null ||
        HistorySyncVersion.compare(version, currentClearVersion) > 0;
  }

  String _canonicalExistingEntityKey(String key) {
    if (histories.containsKey(key) ||
        itemVersions.containsKey(key) ||
        progressVersions.containsKey(key)) {
      return key;
    }
    for (final history in histories.values) {
      if (history.identityVersion == History.legacyIdentity &&
          history.entryKind == HistoryEntryKind.online &&
          History.legacyKey(history.adapterName, history.bangumiItem) == key) {
        return history.key;
      }
    }
    return key;
  }

  String? _newerVersion(String? a, String? b) {
    if (a == null) {
      return b;
    }
    if (b == null) {
      return a;
    }
    return HistorySyncVersion.compare(a, b) >= 0 ? a : b;
  }

  static Map<String, String> _canonicalizeVersionMap(
    Map<String, String> versions,
    String Function(String key) canonicalKey,
  ) {
    final result = <String, String>{};
    for (final entry in versions.entries) {
      final key = canonicalKey(entry.key);
      final existing = result[key];
      if (existing == null ||
          HistorySyncVersion.compare(entry.value, existing) > 0) {
        result[key] = entry.value;
      }
    }
    return result;
  }

  static Map<String, Map<Object, String>> _canonicalizeProgressVersionMap(
    Map<String, Map<Object, String>> versions,
    String Function(String key) canonicalKey,
  ) {
    final result = <String, Map<Object, String>>{};
    for (final entry in versions.entries) {
      final key = canonicalKey(entry.key);
      final target = result.putIfAbsent(key, () => {});
      for (final episodeVersion in entry.value.entries) {
        final existing = target[episodeVersion.key];
        if (existing == null ||
            HistorySyncVersion.compare(episodeVersion.value, existing) > 0) {
          target[episodeVersion.key] = episodeVersion.value;
        }
      }
    }
    return result;
  }
}

class HistorySyncMerger {
  static HistorySyncSnapshot merge({
    required HistorySyncSnapshot snapshot,
    required Iterable<HistorySyncEvent> events,
  }) {
    final state = HistorySyncState.fromSnapshot(snapshot);
    final sortedEvents = events.toList()
      ..sort((a, b) => HistorySyncVersion.compare(a.version, b.version));
    for (final event in sortedEvents) {
      state.apply(event);
    }
    return state.toSnapshot();
  }

  HistorySyncMerger._();
}

/// Incrementally reduces history events without retaining the full stream.
///
/// Only the latest last-write-wins event for each progress slot, watch state,
/// delete tombstone, and global clear is retained. The bounded set is sorted
/// when materializing a snapshot so results stay identical even when files
/// arrive in a different order.
class HistorySyncStreamMerger {
  HistorySyncStreamMerger(HistorySyncSnapshot snapshot) : _snapshot = snapshot;

  final HistorySyncSnapshot _snapshot;
  final Map<String, HistorySyncEvent> _progressEvents = {};
  final Map<String, HistorySyncEvent> _watchStateEvents = {};
  final Map<String, HistorySyncEvent> _deleteEvents = {};
  HistorySyncEvent? _clearEvent;

  void add(HistorySyncEvent event) {
    _validate(event);
    switch (event.op) {
      case HistorySyncOp.upsertProgress:
        final entityKey = _upsertEntityKey(event);
        _keepLatest(_progressEvents, '$entityKey:${event.progressKey}', event);
        if (_carriesLegacyWatchState(event)) {
          _keepLatest(_watchStateEvents, entityKey, event);
        }
      case HistorySyncOp.upsertWatchState:
        _keepLatest(_watchStateEvents, _upsertEntityKey(event), event);
      case HistorySyncOp.deleteHistory:
        _keepLatest(
          _deleteEvents,
          event.entityKey ?? 'invalid-delete:${event.eventId}',
          event,
        );
      case HistorySyncOp.clearAll:
        final current = _clearEvent;
        if (current == null ||
            HistorySyncVersion.compare(event.version, current.version) > 0) {
          _clearEvent = event;
        }
    }
  }

  void addAll(Iterable<HistorySyncEvent> events) {
    for (final event in events) {
      add(event);
    }
  }

  HistorySyncSnapshot snapshot() {
    final uniqueEvents = <String, HistorySyncEvent>{};
    final clearEvent = _clearEvent;
    if (clearEvent != null) {
      uniqueEvents[clearEvent.eventId] = clearEvent;
    }
    for (final events in [
      _deleteEvents.values,
      _watchStateEvents.values,
      _progressEvents.values,
    ]) {
      for (final event in events) {
        uniqueEvents[event.eventId] = event;
      }
    }
    final sortedEvents = uniqueEvents.values.toList()
      ..sort((a, b) => HistorySyncVersion.compare(a.version, b.version));
    final state = HistorySyncState.fromSnapshot(_snapshot);
    for (final event in sortedEvents) {
      state.apply(event);
    }
    return state.toSnapshot();
  }

  void _keepLatest(
    Map<String, HistorySyncEvent> events,
    String key,
    HistorySyncEvent candidate,
  ) {
    final current = events[key];
    if (current == null ||
        HistorySyncVersion.compare(candidate.version, current.version) > 0) {
      events[key] = candidate;
    }
  }

  /// Callers must run [_validate] first: upsert events always carry
  /// [HistorySyncEvent.adapterName] and [HistorySyncEvent.bangumiItem].
  String _upsertEntityKey(HistorySyncEvent event) {
    return History.scopedKey(
      event.adapterName!,
      event.bangumiItem!,
      HistoryEntryKind.normalize(event.entryKind ?? HistoryEntryKind.online),
      source: event.source,
      identityVersion: event.identityVersion,
    );
  }

  void _validate(HistorySyncEvent event) {
    switch (event.op) {
      case HistorySyncOp.upsertProgress:
        if (event.bangumiItem == null ||
            event.adapterName == null ||
            event.episode == null ||
            event.road == null ||
            event.progressMs == null) {
          throw const FormatException('Invalid upsertProgress history event');
        }
      case HistorySyncOp.upsertWatchState:
        if (event.bangumiItem == null ||
            event.adapterName == null ||
            event.episode == null) {
          throw const FormatException('Invalid upsertWatchState history event');
        }
      case HistorySyncOp.deleteHistory:
      case HistorySyncOp.clearAll:
    }
  }
}

bool _carriesLegacyWatchState(HistorySyncEvent event) {
  final hasWatchStatePayload = event.carriesWatchState ||
      event.lastSrc != null ||
      event.lastWatchEpisodeName != null;
  return hasWatchStatePayload && !event.eventId.startsWith('local-state:');
}

class HistorySyncVersion {
  static String of({
    required int updatedAt,
    required String eventId,
  }) {
    return '${updatedAt.toString().padLeft(16, '0')}|$eventId';
  }

  static ({int updatedAt, String eventId}) parse(String version) {
    final separator = version.indexOf('|');
    if (separator < 1) {
      throw const FormatException('Invalid history event clock');
    }
    return (
      updatedAt: int.parse(version.substring(0, separator)),
      eventId: version.substring(separator + 1),
    );
  }

  static int compare(String a, String b) {
    return a.compareTo(b);
  }

  HistorySyncVersion._();
}

class HistorySyncCodec {
  static List<HistorySyncEvent> eventsFromJsonLines(String content) {
    return const LineSplitter()
        .convert(content)
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => HistorySyncEvent.fromJson(
              Map<String, dynamic>.from(jsonDecode(line) as Map),
            ))
        .toList();
  }

  static String eventsToJsonLines(Iterable<HistorySyncEvent> events) {
    final lines = events.map((event) => jsonEncode(event.toJson())).join('\n');
    return lines.isEmpty ? '' : '$lines\n';
  }

  static History historyFromJson(Map<String, dynamic> json) {
    final history = History(
      bangumiItemFromJson(
          Map<String, dynamic>.from(json['bangumiItem'] as Map)),
      (json['lastWatchEpisode'] as num).toInt(),
      json['adapterName'] as String,
      DateTime.fromMillisecondsSinceEpoch(
          (json['lastWatchTime'] as num).toInt()),
      json['lastSrc'] as String? ?? '',
      json['lastWatchEpisodeName'] as String? ?? '',
      entryKind: json['entryKind'] as String? ?? HistoryEntryKind.online,
      episodePageUrl: json['episodePageUrl'] as String? ?? '',
      identityVersion:
          (json['identityVersion'] as num?)?.toInt() ?? History.legacyIdentity,
      sourceTitle: json['sourceTitle'] as String? ?? '',
    );
    history.progresses = {
      for (final entry in Map<String, dynamic>.from(
        json['progresses'] as Map,
      ).entries)
        (int.tryParse(entry.key) ?? entry.key): progressFromJson(
          Map<String, dynamic>.from(entry.value as Map),
        ),
    };
    return history;
  }

  static Map<String, dynamic> historyToJson(History history) {
    return {
      'bangumiItem': bangumiItemToJson(history.bangumiItem),
      'lastWatchEpisode': history.lastWatchEpisode,
      'adapterName': history.adapterName,
      'lastWatchTime': history.lastWatchTime.millisecondsSinceEpoch,
      'lastSrc': history.lastSrc,
      'lastWatchEpisodeName': history.lastWatchEpisodeName,
      'entryKind': history.entryKind,
      'episodePageUrl': history.episodePageUrl,
      'identityVersion': history.identityVersion,
      'sourceTitle': history.sourceTitle,
      'progresses': {
        for (final entry in history.progresses.entries)
          entry.key.toString(): progressToJson(entry.value),
      },
    };
  }

  static Progress progressFromJson(Map<String, dynamic> json) {
    return Progress(
      (json['episode'] as num).toInt(),
      (json['road'] as num).toInt(),
      (json['progressMs'] as num).toInt(),
      updatedAtMs: (json['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, dynamic> progressToJson(Progress progress) {
    return {
      'episode': progress.episode,
      'road': progress.road,
      'progressMs': progress.progress.inMilliseconds,
      'updatedAtMs': progress.updatedAtMs,
    };
  }

  static BangumiItem bangumiItemFromJson(Map<String, dynamic> json) {
    return BangumiItem(
      id: (json['id'] as num).toInt(),
      type: (json['type'] as num).toInt(),
      name: json['name'] as String? ?? '',
      nameCn: json['nameCn'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      airDate: json['airDate'] as String? ?? '',
      airWeekday: (json['airWeekday'] as num?)?.toInt() ?? 0,
      rank: (json['rank'] as num?)?.toInt() ?? 0,
      images: Map<String, String>.from((json['images'] as Map?) ?? const {}),
      tags: ((json['tags'] as List?) ?? const [])
          .map((tag) =>
              BangumiTag.fromJson(Map<String, dynamic>.from(tag as Map)))
          .toList(),
      alias: ((json['alias'] as List?) ?? const [])
          .map((alias) => alias.toString())
          .toList(),
      ratingScore: (json['ratingScore'] as num?)?.toDouble() ?? 0,
      votes: (json['votes'] as num?)?.toInt() ?? 0,
      votesCount: ((json['votesCount'] as List?) ?? const [])
          .map((vote) => (vote as num).toInt())
          .toList(),
      info: json['info'] as String? ?? '',
    );
  }

  static Map<String, dynamic> bangumiItemToJson(BangumiItem item) {
    return {
      'id': item.id,
      'type': item.type,
      'name': item.name,
      'nameCn': item.nameCn,
      'summary': item.summary,
      'airDate': item.airDate,
      'airWeekday': item.airWeekday,
      'rank': item.rank,
      'images': item.images,
      'tags': item.tags.map((tag) => tag.toJson()).toList(),
      'alias': item.alias,
      'ratingScore': item.ratingScore,
      'votes': item.votes,
      'votesCount': item.votesCount,
      'info': item.info,
    };
  }

  HistorySyncCodec._();
}
