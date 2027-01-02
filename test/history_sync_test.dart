import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/history/history_sync.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';
import 'package:kazumi/utils/episode_url.dart';

void main() {
  group('HistorySyncDevice', () {
    test('generates stable UUID-shaped identifiers', () {
      final first = HistorySyncDevice.generateDeviceId();
      final second = HistorySyncDevice.generateDeviceId();

      expect(first, isNot(second));
      expect(
        first,
        matches(RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        )),
      );
    });
  });

  group('HistorySyncMerger', () {
    History season(
      String src,
      String page,
      int time,
      int position, {
      int version = History.sourceIdentity,
      String kind = HistoryEntryKind.online,
      int episode = 1,
    }) {
      final row = History(
        _item(1),
        episode,
        'sorani',
        DateTime.fromMillisecondsSinceEpoch(time),
        src,
        'EP$episode',
        entryKind: kind,
        episodePageUrl: page,
        identityVersion: version,
        sourceTitle: src,
      );
      row.progresses[row.progressKey(episode, page)] =
          Progress(episode, 0, position, updatedAtMs: time);
      return row;
    }

    HistorySyncSnapshot checkpoint(List<History> rows) {
      final json = HistorySyncSnapshot.fromHistories(rows).toJson();
      return HistorySyncSnapshot.fromJson(jsonDecode(jsonEncode(json)));
    }

    List<HistorySyncSnapshot> bothOrders(
      HistorySyncSnapshot a,
      HistorySyncSnapshot b,
    ) => [a.importInto(b), b.importInto(a)];

    HistorySyncSnapshot delete(
      HistorySyncSnapshot snapshot,
      String key,
      int time,
    ) => HistorySyncMerger.merge(snapshot: snapshot, events: [
      HistorySyncEvent.deleteHistory(
        deviceId: 'B', seq: 1, entityKey: key, updatedAt: time,
      ),
    ]);

    test('double-slash page keys survive repeated snapshot imports', () {
      const page = 'https://old.test//play/1-1.html?ref=1#ep';
      final key = episodeUrlKey(page);
      expect(key, page);
      expect(episodeUrlKey(key), key);
      final row = season('/series', page, 100, 600000);
      var snapshot = checkpoint([row]);
      for (var i = 0; i < 2; i++) {
        snapshot = snapshot.importInto(HistorySyncSnapshot.empty());
        expect(snapshot.histories.single.lastProgress?.progress.inSeconds, 600);
        snapshot = checkpoint(snapshot.histories);
      }
    });

    test(
      'two devices converge after independent upgrades, deletion and repeated imports',
      () {
        final legacyA = checkpoint([
          season('season A', '/a', 100, 600000, version: 1),
        ]);
        final b = season('season B', '/b', 130, 180000);
        final deviceA = legacyA.importInto(checkpoint([b]));
        final aKey = deviceA.histories
            .singleWhere((row) => row.lastSrc == 'season A')
            .key;
        final deleted = delete(deviceA, aKey, 200);
        final offline = checkpoint([season('season B', '/b', 250, 210000)]);
        final lateUpgrade = legacyA.importInto(offline);
        for (final merged in bothOrders(lateUpgrade, deleted)) {
          final restored = HistorySyncSnapshot.fromJson(merged.toJson());
          final row = legacyA.importInto(restored).histories.single;
          expect(row.lastSrc, 'season B');
          expect(row.lastProgress!.progress.inMinutes, 3);
          expect(row.lastProgress!.progress.inSeconds, 210);
        }
      },
    );

    test(
      'a v1 page keeps its source when a later episode becomes the last watch',
      () {
        final first = season('s1', '/1', 100, 12, version: 1);
        final before = checkpoint([first]);
        final migrated = before.importInto(HistorySyncSnapshot.empty());
        final deleted = delete(migrated, migrated.histories.single.key, 300);
        final second = season('s2', '/2', 200, 18, version: 1, episode: 2)
          ..progresses[1] = first.lastProgress!;
        final merged = checkpoint([second]).retainLegacyPages([before]);
        final upgraded = merged.importInto(HistorySyncSnapshot.empty());
        expect(upgraded.histories, hasLength(2));
        for (final result in bothOrders(upgraded, deleted)) {
          expect(result.histories.single.lastSrc, 's2');
          expect(result.histories.single.lastProgress!.episode, 2);
        }
        // A different watch in the same numeric slot must not inherit s1.
        second.progresses[1] = Progress(1, 0, 31, updatedAtMs: 150);
        final replaced = checkpoint([second]).retainLegacyPages([before]);
        final rows = replaced.importInto(deleted).histories;
        final archive = rows.singleWhere((row) => !row.usesPages);
        expect(archive.progresses[1]!.progress.inMilliseconds, 31);
      },
    );

    test(
      'clear and v1 deletion preserve subsequent watches in either checkpoint order',
      () {
        final before = season('s1', '/a', 100, 600);
        final after = season('s2', '/b', 300, 800);
        final watched = checkpoint([before, after]);
        for (final event in [
          HistorySyncEvent.clearAll(deviceId: 'B', seq: 1, updatedAt: 200),
          HistorySyncEvent.deleteHistory(
            deviceId: 'B',
            seq: 2,
            updatedAt: 200,
            entityKey: History.getKey('sorani', _item(1)),
          ),
        ]) {
          final barrier = HistorySyncMerger.merge(
            snapshot: HistorySyncSnapshot.empty(),
            events: [event],
          );
          for (final merged in bothOrders(watched, barrier)) {
            expect(merged.histories.map((h) => h.lastSrc), ['s2']);
            expect(
              merged.histories.single.lastProgress!.progress.inMilliseconds,
              800,
            );
          }
        }
      },
    );

    test(
      'a delete of unattributed old history leaves the identified season intact',
      () {
        final raw = season('s1', '/a', 300, 600, version: 1)
          ..progresses[2] = Progress(2, 0, 200, updatedAtMs: 100);
        final legacy = checkpoint([raw]);
        final imported = legacy.importInto(HistorySyncSnapshot.empty());
        final archive = imported.histories.singleWhere((h) => !h.usesPages);
        final deleted = delete(imported, archive.key, 400);
        final remaining = legacy.importInto(deleted).histories.single;
        expect(remaining.lastProgress!.progress.inMilliseconds, 600);
        expect(remaining.progresses, hasLength(1));
      },
    );

    test(
      'progress on reordered pages survives a checkpoint and stale peer replay',
      () {
        final history = season('s1', '/b', 300, 180);
        history.progresses['page:/a'] = Progress(1, 0, 600, updatedAtMs: 100);
        final existing = checkpoint([history]);
        final older = checkpoint([season('s1', '/a', 90, 250)]);
        final events = HistorySyncService.buildStateEventsFromHistories(
          existing.histories,
        );
        final result = HistorySyncMerger.merge(snapshot: older, events: events);
        for (final merged in [result, ...bothOrders(existing, older)]) {
          final row = merged.histories.single;
          expect(row.progresses['page:/a']!.progress.inMilliseconds, 600);
          expect(row.lastProgress!.progress.inMilliseconds, 180);
        }
      },
    );

    test('slash variants from two devices update the same episode progress', () {
      final older = season('s1', '/play/1?p=2', 100, 180000);
      final newer = season('s1', '/play/1/?p=2', 200, 600000);
      final progress = HistorySyncEvent.upsertProgress(
        deviceId: 'B', seq: 1, history: newer, episode: 1, road: 0,
        progressMs: 600000, updatedAt: 200,
      );
      expect(progress.episodePageUrl, '/play/1/?p=2');
      final merged = HistorySyncMerger.merge(
        snapshot: checkpoint([older]),
        events: [
          progress,
          HistorySyncEvent.upsertWatchState(
            deviceId: 'B', seq: 2, history: newer, episode: 1, updatedAt: 200,
          ),
        ],
      );
      final restored =
          HistorySyncSnapshot.fromJson(merged.toJson()).histories.single;
      expect(restored.episodePageUrl, '/play/1/?p=2');
      expect(restored.progresses.keys, ['page:/play/1?p=2']);
      expect(restored.lastProgress!.progress.inSeconds, 600);
    });

    test('offline watch state can explicitly clear a previous page', () {
      final history = season(
        '', '', 200, 180000,
        kind: HistoryEntryKind.offline,
        episode: 2,
      )..progresses['page:/ep1'] = Progress(1, 0, 600000, updatedAtMs: 100);
      final saved = checkpoint([history]);
      final restored = saved.importInto(HistorySyncSnapshot.empty());
      final row = restored.histories.single;
      expect(row.lastWatchEpisode, 2);
      expect(row.episodePageUrl, isEmpty);
      expect(row.lastProgress!.progress.inSeconds, 180);
      expect(row.progresses['page:/ep1']!.progress.inSeconds, 600);
    });

    test('round trips separate offline sources at the same episode number', () {
      final events = <HistorySyncEvent>[];
      final a = DownloadRecord.keyFor(1, 'sorani', 'A');
      final b = DownloadRecord.keyFor(1, 'sorani', 'B');
      for (final (seq, source) in [(1, a), (2, b)]) {
        final history = season(
          source, '/$source/1', seq * 100, seq * 1000,
          kind: HistoryEntryKind.offline,
        );
        final event = HistorySyncEvent.upsertProgress(
          deviceId: 'device',
          seq: seq,
          history: history,
          episode: 1,
          road: 0,
          progressMs: seq * 1000,
          updatedAt: seq * 100,
        );
        events.add(HistorySyncEvent.fromJson(event.toJson()));
      }
      final batch = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: events,
      );
      expect(
        {
          for (final h in batch.histories)
            h.lastSrc: h.lastProgress!.progress.inSeconds,
        },
        {a: 1, b: 2},
      );
      final streamed = HistorySyncStreamMerger(HistorySyncSnapshot.empty());
      streamed.addAll(events);
      expect(
        _canonicalSnapshot(streamed.snapshot()),
        _canonicalSnapshot(batch),
      );
      // A main-branch offline deletion covered the whole item and rule.
      final deletion = delete(HistorySyncSnapshot.empty(), 'sorani1::offline', 150);
      for (final result in bothOrders(deletion, batch)) {
        expect(result.histories.single.lastSrc, b);
      }
    });

    test('merges progress per episode instead of replacing whole history', () {
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10 * 1000,
          ),
          ..._upsertPair(
            deviceId: 'device-b',
            seq: 1,
            updatedAt: 2000,
            episode: 2,
            progressMs: 20 * 1000,
          ),
        ],
      );

      final history = merged.histories.single;
      expect(history.lastWatchEpisode, 2);
      expect(history.progresses[1]!.progress.inSeconds, 10);
      expect(history.progresses[2]!.progress.inSeconds, 20);
    });

    test('clearAll prevents older events from being resurrected', () {
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10,
          ),
          HistorySyncEvent.clearAll(
            deviceId: 'device-b',
            seq: 1,
            updatedAt: 2000,
          ),
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 2,
            updatedAt: 1500,
            episode: 2,
            progressMs: 20,
          ),
          ..._upsertPair(
            deviceId: 'device-c',
            seq: 1,
            updatedAt: 3000,
            episode: 3,
            progressMs: 30,
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.lastWatchEpisode, 3);
      expect(merged.histories.single.progresses.keys, [3]);
      expect(merged.clearVersion, isNotNull);
    });

    test('deleteHistory blocks older upserts but allows newer watches', () {
      final entityKey = History.getKey('plugin', _item(1));
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10,
          ),
          HistorySyncEvent.deleteHistory(
            deviceId: 'device-b',
            seq: 1,
            entityKey: entityKey,
            updatedAt: 2000,
          ),
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 2,
            updatedAt: 1500,
            episode: 2,
            progressMs: 20,
          ),
          ..._upsertPair(
            deviceId: 'device-a',
            seq: 3,
            updatedAt: 2500,
            episode: 3,
            progressMs: 30,
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.progresses.keys, [3]);
      expect(merged.deletedVersions, contains(entityKey));
    });

    test('a v1 rewatch cannot revive a deleted season on another device', () {
      final first = season('s1', '/one', 100, 10, version: 1);
      final second = season('s2', '/two', 300, 20, version: 1);
      final upgraded =
          checkpoint([first]).importInto(HistorySyncSnapshot.empty());
      final replay = HistorySyncMerger.merge(
        snapshot: delete(checkpoint([first]), first.key, 200),
        events: HistorySyncEvent.fromHistory(second).toList(),
      );
      final restored = HistorySyncSnapshot.fromJson(
        jsonDecode(jsonEncode(replay.toJson())),
      );
      final late = restored.importInto(HistorySyncSnapshot.empty());
      for (final merged in bothOrders(upgraded, late)) {
        expect(merged.histories.single.lastSrc, 's2');
        expect(merged.histories.single.lastProgress!.progress.inMilliseconds, 20);
      }
    });

    test('legacy delete tombstone blocks older online upserts from snapshot',
        () {
      final legacyKey = History.legacyKey('plugin', _item(1));
      final deleteVersion = HistorySyncVersion.of(
        updatedAt: 2000,
        eventId: 'legacy-delete',
      );
      final snapshot = HistorySyncSnapshot.fromJson({
        'generatedAt': 2000,
        'histories': [],
        'itemVersions': {},
        'progressVersions': {},
        'deletedVersions': {legacyKey: deleteVersion},
      });

      final merged = HistorySyncMerger.merge(
        snapshot: snapshot,
        events: [
          _legacyUpsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1500,
            episode: 1,
            progressMs: 10,
          ),
        ],
      );

      expect(merged.histories, isEmpty);
      expect(merged.deletedVersions, containsPair(legacyKey, deleteVersion));
    });

    test('newer online upsert keeps the legacy deletion barrier', () {
      final legacyKey = History.legacyKey('plugin', _item(1));
      final scopedKey = History.getKey('plugin', _item(1));
      final deleteVersion = HistorySyncVersion.of(
        updatedAt: 2000,
        eventId: 'legacy-delete',
      );

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot(
          generatedAt: 2000,
          histories: const [],
          itemVersions: const {},
          progressVersions: const {},
          deletedVersions: {legacyKey: deleteVersion},
        ),
        events: [
          _legacyUpsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 2500,
            episode: 2,
            progressMs: 20,
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.key, scopedKey);
      expect(merged.histories.single.lastWatchEpisode, 2);
      expect(merged.deletedVersions, containsPair(legacyKey, deleteVersion));
    });

    test('legacy delete tombstone does not block offline upserts', () {
      final legacyKey = History.legacyKey('plugin', _item(1));
      final deleteVersion = HistorySyncVersion.of(
        updatedAt: 2000,
        eventId: 'legacy-delete',
      );

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot(
          generatedAt: 2000,
          histories: const [],
          itemVersions: const {},
          progressVersions: const {},
          deletedVersions: {legacyKey: deleteVersion},
        ),
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1500,
            episode: 1,
            progressMs: 10,
            entryKind: HistoryEntryKind.offline,
            episodePageUrl: '/offline/1',
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.entryKind, HistoryEntryKind.offline);
      expect(merged.deletedVersions, containsPair(legacyKey, deleteVersion));
    });

    test('legacy tombstone is not canonicalized onto offline snapshot history',
        () {
      final offlineHistory = History(
        _item(1),
        1,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        '',
        'EP1',
        entryKind: HistoryEntryKind.offline,
        episodePageUrl: '/offline/1',
      );
      final legacyKey = History.legacyKey('plugin', _item(1));
      final offlineKey = History.getKey(
        'plugin',
        _item(1),
        entryKind: HistoryEntryKind.offline,
      );
      final deleteVersion = HistorySyncVersion.of(
        updatedAt: 2000,
        eventId: 'legacy-delete',
      );
      final snapshot = HistorySyncSnapshot.fromJson({
        'generatedAt': 2000,
        'histories': [HistorySyncCodec.historyToJson(offlineHistory)],
        'itemVersions': {},
        'progressVersions': {},
        'deletedVersions': {legacyKey: deleteVersion},
      });

      final merged = HistorySyncMerger.merge(
        snapshot: snapshot,
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1500,
            episode: 1,
            progressMs: 10,
            entryKind: HistoryEntryKind.offline,
            episodePageUrl: '/offline/1',
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.key, offlineKey);
      expect(
          merged.histories.single.progresses[1]!.progress.inMilliseconds, 10);
      expect(merged.deletedVersions, containsPair(legacyKey, deleteVersion));
      expect(merged.deletedVersions.containsKey(offlineKey), isFalse);
    });

    test('legacy delete event does not delete an existing offline history', () {
      final offlineHistory = History(
        _item(1),
        1,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        '',
        'EP1',
        entryKind: HistoryEntryKind.offline,
        episodePageUrl: '/offline/1',
      );
      final legacyKey = History.legacyKey('plugin', _item(1));
      final offlineKey = History.getKey(
        'plugin',
        _item(1),
        entryKind: HistoryEntryKind.offline,
      );

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot(
          generatedAt: 1000,
          histories: [offlineHistory],
          itemVersions: const {},
          progressVersions: const {},
          deletedVersions: const {},
        ),
        events: [
          HistorySyncEvent.deleteHistory(
            deviceId: 'device-a',
            seq: 1,
            entityKey: legacyKey,
            updatedAt: 2000,
          ),
        ],
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.key, offlineKey);
      expect(merged.deletedVersions, contains(legacyKey));
      expect(merged.deletedVersions.containsKey(offlineKey), isFalse);
    });

    test('uses deterministic tie-breakers when timestamps are equal', () {
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10,
          ),
          _upsert(
            deviceId: 'device-b',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 20,
          ),
        ],
      );

      expect(
          merged.histories.single.progresses[1]!.progress.inMilliseconds, 20);
    });

    test('preserves playback entry metadata when merging progress', () {
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10 * 1000,
            entryKind: HistoryEntryKind.offline,
            episodePageUrl: '/episode/1',
          ),
        ],
      );

      final history = merged.histories.single;
      expect(history.entryKind, HistoryEntryKind.offline);
      expect(history.episodePageUrl, '/episode/1');
    });

    test('keeps online and offline progress separate for the same episode', () {
      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 1000,
            episode: 1,
            progressMs: 10 * 1000,
            entryKind: HistoryEntryKind.online,
            episodePageUrl: '/online/1',
          ),
          _upsert(
            deviceId: 'device-b',
            seq: 1,
            updatedAt: 2000,
            episode: 1,
            progressMs: 20 * 1000,
            entryKind: HistoryEntryKind.offline,
            episodePageUrl: '/offline/1',
          ),
        ],
      );

      expect(merged.histories, hasLength(2));
      final online = merged.histories.singleWhere(
        (history) => history.entryKind == HistoryEntryKind.online,
      );
      final offline = merged.histories.singleWhere(
        (history) => history.entryKind == HistoryEntryKind.offline,
      );
      expect(online.key, History.getKey('plugin', _item(1)));
      expect(
        offline.key,
        History.getKey(
          'plugin',
          _item(1),
          entryKind: HistoryEntryKind.offline,
        ),
      );
      expect(online.progresses[1]!.progress.inSeconds, 10);
      expect(offline.progresses[1]!.progress.inSeconds, 20);
    });

    test('canonicalizes legacy snapshot keys to online scoped keys', () {
      final history = History(
        _item(1),
        1,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        'https://example.com/video',
        'EP1',
      );
      history.progresses[1] = Progress(
        1,
        0,
        10 * 1000,
        updatedAtMs: 1500,
      );
      final legacyKey = History.legacyKey('plugin', _item(1));
      final scopedKey = History.getKey('plugin', _item(1));
      final legacyVersion = HistorySyncVersion.of(
        updatedAt: 1000,
        eventId: 'legacy',
      );
      final progressVersion = HistorySyncVersion.of(
        updatedAt: 1500,
        eventId: 'legacy-progress',
      );

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot(
          generatedAt: 2000,
          histories: [history],
          itemVersions: {legacyKey: legacyVersion},
          progressVersions: {
            legacyKey: {1: progressVersion},
          },
          deletedVersions: const {},
        ),
        events: const [],
      );

      expect(merged.histories.single.key, scopedKey);
      expect(merged.itemVersions, containsPair(scopedKey, legacyVersion));
      expect(
        merged.progressVersions[scopedKey],
        containsPair(1, progressVersion),
      );
      expect(merged.itemVersions.containsKey(legacyKey), isFalse);
      expect(merged.progressVersions.containsKey(legacyKey), isFalse);
    });

    test('keeps watch state when local-state progress events share a timestamp',
        () {
      final history = History(
        _item(1),
        11,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        'https://example.com/video',
        'EP11',
      );
      history.progresses[6] = Progress(6, 0, 6 * 1000);
      history.progresses[11] = Progress(11, 0, 11 * 1000);

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.fromHistories([history]),
        events: [
          _localStateUpsert(
            history: history,
            episode: 11,
            progressMs: 11 * 1000,
          ),
          _localStateUpsert(
            history: history,
            episode: 6,
            progressMs: 6 * 1000,
          ),
        ],
      );

      final mergedHistory = merged.histories.single;
      expect(mergedHistory.lastWatchEpisode, 11);
      expect(mergedHistory.lastWatchEpisodeName, 'EP11');
      expect(mergedHistory.progresses[6]!.progress.inSeconds, 6);
      expect(mergedHistory.progresses[11]!.progress.inSeconds, 11);
    });

    test('upsertProgress does not replace the latest watch state', () {
      final history = History(
        _item(1),
        5,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        'https://example.com/video',
        'EP5',
      );
      history.progresses[5] = Progress(5, 0, 5 * 1000);

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.fromHistories([history]),
        events: [
          _upsert(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 2000,
            episode: 7,
            progressMs: 7 * 1000,
          ),
        ],
      );

      final mergedHistory = merged.histories.single;
      expect(mergedHistory.lastWatchEpisode, 5);
      expect(mergedHistory.lastWatchEpisodeName, 'EP5');
      expect(mergedHistory.progresses[7]!.progress.inSeconds, 7);
    });

    test('upsertWatchState updates latest episode metadata', () {
      final history = History(
        _item(1),
        5,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        'https://example.com/video',
        'EP5',
      );
      history.progresses[5] = Progress(5, 0, 5 * 1000);

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.fromHistories([history]),
        events: [
          _watchState(
            deviceId: 'device-a',
            seq: 1,
            updatedAt: 2000,
            episode: 7,
          ),
        ],
      );

      final mergedHistory = merged.histories.single;
      expect(mergedHistory.lastWatchEpisode, 7);
      expect(mergedHistory.lastWatchTime.millisecondsSinceEpoch, 2000);
      expect(mergedHistory.lastSrc, 'https://example.com/video');
      expect(mergedHistory.lastWatchEpisodeName, 'EP7');
    });

    test('legacy upsertProgress payload can still update watch state', () {
      final legacyEvent = _legacyUpsert(
        deviceId: 'device-a',
        seq: 1,
        updatedAt: 1000,
        episode: 9,
        progressMs: 9 * 1000,
      );
      final restored = HistorySyncCodec.eventsFromJsonLines(
        HistorySyncCodec.eventsToJsonLines([legacyEvent]),
      );

      final merged = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: restored,
      );

      final mergedHistory = merged.histories.single;
      expect(mergedHistory.lastWatchEpisode, 9);
      expect(mergedHistory.lastWatchEpisodeName, 'EP9');
      expect(mergedHistory.progresses[9]!.progress.inSeconds, 9);

      final streamMerger = HistorySyncStreamMerger(HistorySyncSnapshot.empty())
        ..add(legacyEvent);
      final streamedHistory = streamMerger.snapshot().histories.single;
      expect(streamedHistory.lastWatchEpisode, 9);
      expect(streamedHistory.lastWatchEpisodeName, 'EP9');
      expect(streamedHistory.progresses[9]!.progress.inSeconds, 9);
    });

    test('stream merger matches sorted merge for out-of-order events', () {
      final events = <HistorySyncEvent>[
        ..._upsertPair(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
        HistorySyncEvent.deleteHistory(
          deviceId: 'device-a',
          seq: 3,
          entityKey: History.getKey('plugin', _item(1)),
          updatedAt: 2000,
        ),
        ..._upsertPair(
          deviceId: 'device-b',
          seq: 1,
          updatedAt: 2500,
          episode: 3,
          progressMs: 30,
        ),
        HistorySyncEvent.clearAll(
          deviceId: 'device-c',
          seq: 1,
          updatedAt: 3000,
        ),
        ..._upsertPair(
          deviceId: 'device-a',
          seq: 4,
          updatedAt: 3500,
          episode: 4,
          progressMs: 40,
        ),
      ];
      final expected = HistorySyncMerger.merge(
        snapshot: HistorySyncSnapshot.empty(),
        events: events,
      );
      final streamMerger = HistorySyncStreamMerger(HistorySyncSnapshot.empty());

      for (final event in events.reversed) {
        streamMerger.add(event);
      }

      expect(
        _canonicalSnapshot(streamMerger.snapshot()),
        _canonicalSnapshot(expected),
      );
    });

    test('stream merger is permutation-equivalent to sorted merge', () {
      final events = <HistorySyncEvent>[];
      for (var index = 0; index < 80; index++) {
        final updatedAt = 1000 + ((index * 37) % 53);
        switch (index % 11) {
          case 0:
            events.add(
              HistorySyncEvent.clearAll(
                deviceId: 'device-c',
                seq: index + 1,
                updatedAt: updatedAt,
              ),
            );
          case 1:
            events.add(
              HistorySyncEvent.deleteHistory(
                deviceId: 'device-b',
                seq: index + 1,
                entityKey: History.getKey('plugin', _item(1)),
                updatedAt: updatedAt,
              ),
            );
          case 2:
          case 3:
            events.add(
              _watchState(
                deviceId: 'device-b',
                seq: index + 1,
                updatedAt: updatedAt,
                episode: (index % 4) + 1,
              ),
            );
          default:
            events.add(
              _upsert(
                deviceId: 'device-a',
                seq: index + 1,
                updatedAt: updatedAt,
                episode: (index % 4) + 1,
                progressMs: index * 100,
              ),
            );
        }
      }
      final expected = _canonicalSnapshot(
        HistorySyncMerger.merge(
          snapshot: HistorySyncSnapshot.empty(),
          events: events,
        ),
      );

      for (var seed = 0; seed < 20; seed++) {
        final shuffled = [...events]..shuffle(Random(seed));
        final merger = HistorySyncStreamMerger(HistorySyncSnapshot.empty())
          ..addAll(shuffled);
        expect(
          _canonicalSnapshot(merger.snapshot()),
          expected,
          reason: 'failed permutation seed $seed',
        );
      }
    });
  });

  group('HistorySyncCodec', () {
    test('round-trips events through json lines', () {
      final events = [
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
        _watchState(
          deviceId: 'device-a',
          seq: 2,
          updatedAt: 1000,
          episode: 1,
        ),
        HistorySyncEvent.clearAll(
          deviceId: 'device-a',
          seq: 3,
          updatedAt: 2000,
        ),
      ];

      final lines = HistorySyncCodec.eventsToJsonLines(events);
      final restored = HistorySyncCodec.eventsFromJsonLines(lines);

      expect(restored.map((event) => event.eventId),
          ['device-a:1', 'device-a:2', 'device-a:3']);
      expect(restored.map((event) => event.op), [
        HistorySyncOp.upsertProgress,
        HistorySyncOp.upsertWatchState,
        HistorySyncOp.clearAll,
      ]);
      expect(restored.first.bangumiItem!.id, 1);
    });
  });

  group('HistorySyncService', () {
    test('builds local state events with entry metadata and progress time', () {
      final history = History(
        _item(1),
        1,
        'plugin',
        DateTime.fromMillisecondsSinceEpoch(1000),
        '',
        'EP1',
        entryKind: HistoryEntryKind.offline,
        episodePageUrl: '/offline/1',
      );
      history.progresses[1] = Progress(
        1,
        2,
        20 * 1000,
        updatedAtMs: 2500,
      );

      final events =
          HistorySyncService.buildStateEventsFromHistories([history]);

      expect(events, hasLength(2));
      final progressEvent = events.singleWhere(
        (event) => event.op == HistorySyncOp.upsertProgress,
      );
      final watchStateEvent = events.singleWhere(
        (event) => event.op == HistorySyncOp.upsertWatchState,
      );
      expect(progressEvent.entityKey, history.key);
      expect(progressEvent.entryKind, HistoryEntryKind.offline);
      expect(progressEvent.episodePageUrl, '/offline/1');
      expect(progressEvent.updatedAt, 2500);
      expect(progressEvent.progressMs, 20 * 1000);
      expect(watchStateEvent.entryKind, HistoryEntryKind.offline);
      expect(watchStateEvent.episodePageUrl, '/offline/1');
      expect(watchStateEvent.carriesWatchState, isTrue);
    });

    test('streams a large event file into bounded history state', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_stream_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final file = File('${directory.path}/events.jsonl');
      final sink = file.openWrite();
      const eventCount = 10000;
      for (var index = 0; index < eventCount; index++) {
        sink.write(
          HistorySyncCodec.eventsToJsonLines([
            _upsert(
              deviceId: 'device-a',
              seq: index + 1,
              updatedAt: index + 1,
              episode: 1,
              progressMs: index,
            ),
          ]),
        );
      }
      await sink.close();

      final merged = await HistorySyncService().mergeEventFiles(
        snapshot: HistorySyncSnapshot.empty(),
        eventFiles: [file],
        inMemoryEvents: const [],
      );

      expect(merged.histories, hasLength(1));
      expect(
        merged.histories.single.progresses[1]!.progress.inMilliseconds,
        eventCount - 1,
      );
      expect(merged.progressVersions.values.single, hasLength(1));
    });

    test('fails closed and preserves malformed event files', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_invalid_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final file = File('${directory.path}/events.jsonl');
      const malformed = '{"eventId":"truncated"';
      await file.writeAsString(malformed, flush: true);

      await expectLater(
        HistorySyncService().mergeEventFiles(
          snapshot: HistorySyncSnapshot.empty(),
          eventFiles: [file],
          inMemoryEvents: const [],
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await file.readAsString(), malformed);
    });

    test('salvages valid lines from a corrupted local event log', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_salvage_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final file = File('${directory.path}/events.jsonl');
      final beforeCrash = HistorySyncCodec.eventsToJsonLines([
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
      ]);
      final afterCrash = HistorySyncCodec.eventsToJsonLines([
        _upsert(
          deviceId: 'device-a',
          seq: 2,
          updatedAt: 2000,
          episode: 2,
          progressMs: 20,
        ),
      ]);
      await file.writeAsString(
        '$beforeCrash{"eventId":"truncated"\n$afterCrash',
        flush: true,
      );

      final merged = await HistorySyncService().mergeEventFiles(
        snapshot: HistorySyncSnapshot.empty(),
        eventFiles: [file],
        inMemoryEvents: const [],
        tolerateMalformedLines: true,
      );

      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.progresses, contains(1));
      expect(merged.histories.single.progresses, contains(2));
    });

    test('upload copy drops malformed lines but keeps valid events', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_upload_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final service = HistorySyncService.forTesting(directory);
      final runDirectory = await directory.createTemp('run-');
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
      ]);
      final activeFile = await service.localChangeLogFile();
      await activeFile.writeAsString(
        '{"eventId":"truncated"\n',
        mode: FileMode.append,
        flush: true,
      );
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 2,
          updatedAt: 2000,
          episode: 2,
          progressMs: 20,
        ),
      ]);

      final uploadFile = await service.copyActiveLogForUpload(runDirectory);

      expect(uploadFile, isNotNull);
      final content = await uploadFile!.readAsString();
      expect(content, contains('device-a:1'));
      expect(content, contains('device-a:2'));
      expect(content, isNot(contains('truncated')));
      expect(HistorySyncCodec.eventsFromJsonLines(content), hasLength(2));

      // The damaged active log converges: malformed lines are gone for good
      // instead of being re-skipped on every following sync.
      final repairedContent = await activeFile.readAsString();
      expect(repairedContent, isNot(contains('truncated')));
      expect(HistorySyncCodec.eventsFromJsonLines(repairedContent),
          hasLength(2));
    });

    test('upload copy returns null when log has no valid events', () async {
      final directory = await Directory.systemTemp.createTemp(
        'kazumi_history_upload_invalid_',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final service = HistorySyncService.forTesting(directory);
      final runDirectory = await directory.createTemp('run-');
      final activeFile = await service.localChangeLogFile();
      await activeFile.parent.create(recursive: true);
      await activeFile.writeAsString('{"eventId":"truncated"\n', flush: true);

      final uploadFile = await service.copyActiveLogForUpload(runDirectory);

      expect(uploadFile, isNull);
      // Fully-damaged log converges to empty instead of lingering.
      expect(await activeFile.readAsString(), isEmpty);
    });

    test('skips malformed remote files transactionally', () async {
      final directory = await Directory.systemTemp.createTemp(
        'kazumi_history_remote_invalid_',
      );
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final malformedFile = File('${directory.path}/malformed.jsonl');
      final validFile = File('${directory.path}/valid.jsonl');
      final validPrefix = HistorySyncCodec.eventsToJsonLines([
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
      ]);
      await malformedFile.writeAsString(
        '$validPrefix{"eventId":"truncated"',
        flush: true,
      );
      await validFile.writeAsString(
        HistorySyncCodec.eventsToJsonLines([
          _upsert(
            deviceId: 'device-b',
            seq: 1,
            updatedAt: 2000,
            episode: 2,
            progressMs: 20,
          ),
        ]),
        flush: true,
      );
      final skippedFiles = <File>[];

      final merged = await HistorySyncService().mergeRemoteEventFiles(
        snapshot: HistorySyncSnapshot.empty(),
        eventFiles: [malformedFile, validFile],
        onInvalidFile: (file, error, stackTrace) async {
          expect(error, isA<FormatException>());
          skippedFiles.add(file);
        },
      );

      expect(skippedFiles, [malformedFile]);
      expect(merged.histories, hasLength(1));
      expect(merged.histories.single.progresses, contains(2));
      expect(merged.histories.single.progresses, isNot(contains(1)));
    });

    test('missing local log aborts import instead of skipping its events', () async {
      final root = await Directory.systemTemp.createTemp('kazumi_missing_');
      addTearDown(() => root.delete(recursive: true));
      await expectLater(
        HistorySyncService().mergeRemoteEventFiles(
          snapshot: HistorySyncSnapshot.empty(),
          eventFiles: [File('${root.path}/missing.jsonl')],
          onInvalidFile: (_, _, _) async => fail('Expected an I/O error'),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('v1 cleanup requires a published import of the same bytes', () async {
      final root = await Directory.systemTemp.createTemp('kazumi_v1_');
      addTearDown(() => root.delete(recursive: true));
      final service = HistorySyncService.forTesting(root);
      final log = File('${root.path}/webdavTemp/history.local.jsonl');
      await log.create(recursive: true);
      await log.writeAsString('{"progressMs":12000}\n');
      final modified = DateTime.utc(2025);
      await log.setLastModified(modified);
      final checkpoint =
          await File('${root.path}/snapshot.json').writeAsString('first');

      // An interrupted import must not be confirmed by another server's sync.
      final batch = await service.legacyLogsForImport(await root.createTemp());
      await service.stageLegacyImport(batch, checkpoint);
      final other = await File('${root.path}/other.json').writeAsString('other');
      await service.confirmLegacyImport(other);
      await service.retireLegacyLogs();
      final remaining = await service.legacyLogsForImport(await root.createTemp());
      expect(remaining, hasLength(1));

      // A restored log can have the same path, length and timestamp.
      await log.writeAsString('{"progressMs":25000}\n');
      await log.setLastModified(modified);
      await service.confirmLegacyImport(checkpoint);
      await service.retireLegacyLogs();
      expect(await batch.single.snapshot.readAsString(), contains('12000'));
      expect(await log.readAsString(), contains('25000'));

      final retry = await service.legacyLogsForImport(await root.createTemp());
      await service.stageLegacyImport(retry, other);
      final restarted = HistorySyncService.forTesting(root);
      await restarted.confirmLegacyImport(other);
      await restarted.retireLegacyLogs();
      expect(await log.exists(), isFalse);
      expect(await retry.single.marker.exists(), isFalse);
    });

    test('checkpoint keeps events appended during an active sync', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_checkpoint_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final service = HistorySyncService.forTesting(directory);
      final runDirectory = await directory.createTemp('run-');
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
      ]);

      final batch = await service.prepareLocalLogs(
        runDirectory: runDirectory,
        forceCheckpoint: true,
      );
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 2,
          updatedAt: 2000,
          episode: 1,
          progressMs: 20,
        ),
      ]);
      await service.completeCheckpoint(batch);

      expect(batch.shouldCheckpoint, isTrue);
      expect(batch.files, hasLength(1));
      expect(await batch.files.single.exists(), isFalse);
      final activeLog = await service.localChangeLogFile();
      final activeContent = await activeLog.readAsString();
      expect(activeContent, contains('device-a:2'));
      expect(activeContent, isNot(contains('device-a:1')));
    });

    test('recovers pending logs left by an interrupted checkpoint', () async {
      final directory =
          await Directory.systemTemp.createTemp('kazumi_history_recovery_');
      addTearDown(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
      final service = HistorySyncService.forTesting(directory);
      final firstRun = await directory.createTemp('run-first-');
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 1,
          updatedAt: 1000,
          episode: 1,
          progressMs: 10,
        ),
      ]);
      await service.prepareLocalLogs(
        runDirectory: firstRun,
        forceCheckpoint: true,
      );
      await service.appendEvents([
        _upsert(
          deviceId: 'device-a',
          seq: 2,
          updatedAt: 2000,
          episode: 1,
          progressMs: 20,
        ),
      ]);

      final secondRun = await directory.createTemp('run-second-');
      final recoveredBatch = await service.prepareLocalLogs(
        runDirectory: secondRun,
        forceCheckpoint: false,
      );
      final merged = await service.mergeEventFiles(
        snapshot: HistorySyncSnapshot.empty(),
        eventFiles: recoveredBatch.files,
        inMemoryEvents: const [],
      );

      expect(recoveredBatch.shouldCheckpoint, isTrue);
      expect(recoveredBatch.files, hasLength(2));
      expect(
        merged.histories.single.progresses[1]!.progress.inMilliseconds,
        20,
      );
    });
  });
}

Map<String, dynamic> _canonicalSnapshot(HistorySyncSnapshot snapshot) {
  final json = snapshot.toJson();
  json.remove('generatedAt');
  final histories = (json['histories'] as List)
      .map((item) => Map<String, dynamic>.from(item as Map))
      .toList()
    ..sort((a, b) => jsonEncode(a).compareTo(jsonEncode(b)));
  json['histories'] = histories;
  return json;
}

HistorySyncEvent _localStateUpsert({
  required History history,
  required int episode,
  required int progressMs,
}) {
  return HistorySyncEvent(
    eventId: 'local-state:${history.key}:$episode:0',
    deviceId: 'local-state',
    seq: 0,
    op: HistorySyncOp.upsertProgress,
    updatedAt: history.lastWatchTime.millisecondsSinceEpoch,
    entityKey: history.key,
    bangumiItem: history.bangumiItem,
    adapterName: history.adapterName,
    episode: episode,
    road: 0,
    progressMs: progressMs,
    lastSrc: history.lastSrc,
    lastWatchEpisodeName: history.lastWatchEpisodeName,
  );
}

HistorySyncEvent _upsert({
  required String deviceId,
  required int seq,
  required int updatedAt,
  required int episode,
  required int progressMs,
  String entryKind = HistoryEntryKind.online,
  String episodePageUrl = '',
}) {
  final history = History(
    _item(1),
    episode,
    'plugin',
    DateTime.fromMillisecondsSinceEpoch(updatedAt),
    'https://example.com/video',
    'EP$episode',
    entryKind: entryKind,
    episodePageUrl: episodePageUrl,
  );
  history.progresses[episode] = Progress(
    episode,
    0,
    progressMs,
    updatedAtMs: updatedAt,
  );
  return HistorySyncEvent.upsertProgress(
    deviceId: deviceId,
    seq: seq,
    history: history,
    episode: episode,
    road: 0,
    progressMs: progressMs,
    updatedAt: updatedAt,
  );
}

HistorySyncEvent _legacyUpsert({
  required String deviceId,
  required int seq,
  required int updatedAt,
  required int episode,
  required int progressMs,
}) {
  return HistorySyncEvent(
    eventId: '$deviceId:$seq',
    deviceId: deviceId,
    seq: seq,
    op: HistorySyncOp.upsertProgress,
    updatedAt: updatedAt,
    entityKey: History.legacyKey('plugin', _item(1)),
    bangumiItem: _item(1),
    adapterName: 'plugin',
    episode: episode,
    road: 0,
    progressMs: progressMs,
    lastSrc: 'https://example.com/video',
    lastWatchEpisodeName: 'EP$episode',
  );
}

HistorySyncEvent _watchState({
  required String deviceId,
  required int seq,
  required int updatedAt,
  required int episode,
}) {
  final history = History(
    _item(1),
    episode,
    'plugin',
    DateTime.fromMillisecondsSinceEpoch(updatedAt),
    'https://example.com/video',
    'EP$episode',
  );
  return HistorySyncEvent.upsertWatchState(
    deviceId: deviceId,
    seq: seq,
    history: history,
    episode: episode,
    updatedAt: updatedAt,
  );
}

List<HistorySyncEvent> _upsertPair({
  required String deviceId,
  required int seq,
  required int updatedAt,
  required int episode,
  required int progressMs,
}) {
  return [
    _upsert(
      deviceId: deviceId,
      seq: seq,
      updatedAt: updatedAt,
      episode: episode,
      progressMs: progressMs,
    ),
    _watchState(
      deviceId: deviceId,
      seq: seq + 1,
      updatedAt: updatedAt,
      episode: episode,
    ),
  ];
}

BangumiItem _item(int id) {
  return BangumiItem(
    id: id,
    type: 2,
    name: 'subject $id',
    nameCn: '条目 $id',
    summary: '',
    airDate: '2026-01-01',
    airWeekday: 4,
    rank: 0,
    images: const {
      'large': '',
      'common': '',
      'medium': '',
      'small': '',
      'grid': '',
    },
    tags: const <BangumiTag>[],
    alias: const [],
    ratingScore: 0,
    votes: 0,
    votesCount: const [],
    info: '',
  );
}
