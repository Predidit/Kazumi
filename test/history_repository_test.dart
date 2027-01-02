import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_tag.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/history/history_migration.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/services/storage/history_storage_coordinator.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/episode_url.dart';

void main() {
  late Directory tempDir;
  late Box<History> historiesBox;
  late bool privateMode;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('kazumi_history_test_');
    Hive.init(tempDir.path);
    _registerAdapters();
    historiesBox = await Hive.openBox<History>('histories');
  });

  setUp(() async {
    privateMode = false;
    await historiesBox.clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('HistoryRepository source metadata', () {
    test('keeps online source isolated from offline history', () async {
      final repository = HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: _noopHistorySync,
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );
      final item = _item(1);

      await repository.updateHistory(
        identity: PlaybackHistoryIdentity.online(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 1,
          episodeTitle: 'EP1',
          road: 0,
          onlineBangumiSrc: 'https://example.com/source',
          episodePageUrl: '/online/1',
        ),
        progress: const Duration(seconds: 10),
      );

      await repository.updateHistory(
        identity: PlaybackHistoryIdentity.offline(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 1,
          episodeTitle: 'EP1 local',
          road: 0,
          episodePageUrl: '/offline/1',
        ),
        progress: const Duration(seconds: 20),
      );

      final online = repository.getHistory(
        'plugin',
        item,
        entryKind: HistoryEntryKind.online,
        source: 'https://example.com/source',
      );
      final offline = repository.getHistory(
        'plugin',
        item,
        entryKind: HistoryEntryKind.offline,
      );

      expect(online, isNotNull);
      expect(offline, isNotNull);
      expect(online!.lastSrc, 'https://example.com/source');
      expect(online.episodePageUrl, '/online/1');
      expect(online.lastProgress!.progress.inSeconds, 10);
      expect(offline!.lastSrc, isEmpty);
      expect(offline.episodePageUrl, '/offline/1');
      expect(offline.lastProgress!.progress.inSeconds, 20);
      expect(online.key, isNot(offline.key));
    });

    HistoryRepository testRepository() => HistoryRepository(
      historiesBox: historiesBox,
      privateModeReader: () => privateMode,
      progressSyncAppender: _noopHistorySync,
      deleteSyncAppender: _noopDeleteSync,
      clearSyncAppender: _noopClearSync,
    );

    test('deleting an unmigrated online row leaves offline history intact', () async {
      final repository = testRepository();
      final item = _item(1);
      final online = History(item, 1, 'plugin', DateTime(2026), '/a', 'EP1');
      final offline = History(item, 1, 'plugin', DateTime(2026), '', 'EP1',
          entryKind: HistoryEntryKind.offline);
      await historiesBox.put(History.legacyKey('plugin', item), online);
      await historiesBox.put(offline.key, offline);
      await repository.deleteHistory(online);
      expect(historiesBox.keys, [offline.key]);
    });

    PlaybackHistoryIdentity offlineEpisode(BangumiItem item, String key) =>
        PlaybackHistoryIdentity.offline(
          bangumiItem: item,
          pluginName: 'plugin',
          recordKey: key,
          episodeNumber: 1,
          episodeTitle: 'EP1',
          road: 0,
          episodePageUrl: key.isEmpty ? '/ep1' : '/$key/1',
        );

    test('two offline sources resume episode one at their own positions', () async {
      final repository = testRepository();
      final item = _item(1);
      final positions = {
        DownloadRecord.keyFor(1, 'plugin', 'A'): 19,
        DownloadRecord.keyFor(1, 'plugin', 'B'): 4,
      };
      for (final entry in positions.entries) {
        await repository.updateHistory(
          identity: offlineEpisode(item, entry.key),
          progress: Duration(seconds: entry.value),
        );
      }
      expect(repository.getAllHistories(), hasLength(2));
      for (final entry in positions.entries) {
        final progress = repository.findProgress(
          item, 'plugin', 1,
          source: entry.key,
          episodePageUrl: '/${entry.key}/1',
          entryKind: HistoryEntryKind.offline,
        );
        expect(progress?.progress.inSeconds, entry.value);
      }
    });

    test(
      'only the matching legacy download can resume an archived slot',
      () async {
        final repository = testRepository();
        final item = _item(1);
        final old = History(
          item, 2, 'plugin', DateTime(2026, 3), '', 'EP2',
          entryKind: HistoryEntryKind.offline, episodePageUrl: '/ep1',
        );
        old.progresses[1] = Progress(1, 0, 600000,
            updatedAtMs: DateTime(2026, 2).millisecondsSinceEpoch);
        old.progresses[2] = Progress(2, 0, 180000);
        await historiesBox.put(old.key, old);
        await GStorage.migrateHistoryBox(historiesBox);

        // EP2 had no page. The stale EP1 URL must not receive its position.
        final archive = historiesBox.values.single;
        expect(archive.identityVersion, History.archivedIdentity);
        expect(archive.episodePageUrl, isEmpty);
        expect(archive.lastWatchEpisode, 2);
        expect(archive.lastProgress!.progress.inSeconds, 180);

        Progress? lookup({
          String source = '',
          int episode = 1,
          int road = 0,
          DateTime? completedAt,
        }) => repository.findProgress(
          item,
          'plugin',
          1,
          source: source,
          entryKind: HistoryEntryKind.offline,
          episodePageUrl: '/ep1',
          legacySlot: (episode: episode, road: road, completedAt: completedAt),
        );
        expect(lookup()?.progress.inSeconds, 600);
        expect(lookup(completedAt: DateTime(2026))?.progress.inSeconds, 600);
        expect(lookup(source: DownloadRecord.keyFor(1, 'plugin', 'B')), isNull);
        expect(lookup(episode: 2), isNull);
        expect(lookup(road: 1), isNull);
        expect(lookup(completedAt: DateTime(2026, 4)), isNull);

        await repository.updateHistory(
          identity: offlineEpisode(item, ''),
          progress: Duration.zero,
        );
        expect(lookup()?.progress, Duration.zero);
      },
    );

    test('does not overwrite existing online source with an empty value',
        () async {
      final repository = HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: _noopHistorySync,
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );
      final item = _item(2);

      await repository.updateHistory(
        identity: PlaybackHistoryIdentity.online(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 1,
          episodeTitle: 'EP1',
          road: 0,
          onlineBangumiSrc: 'https://example.com/source',
          episodePageUrl: '/online/1',
        ),
        progress: const Duration(seconds: 10),
      );

      await repository.updateHistory(
        identity: PlaybackHistoryIdentity.online(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 2,
          episodeTitle: 'EP2',
          road: 1,
          onlineBangumiSrc: '',
          episodePageUrl: '/online/2',
        ),
        progress: const Duration(seconds: 30),
      );

      final history = repository.getHistory(
        'plugin',
        item,
        entryKind: HistoryEntryKind.online,
        source: 'https://example.com/source',
      );

      expect(history, isNotNull);
      expect(history!.lastSrc, 'https://example.com/source');
      expect(history.lastWatchEpisode, 1);
      expect(history.episodePageUrl, '/online/1');
      expect(history.lastProgress!.progress.inSeconds, 10);
      expect(repository.getAllHistories(), hasLength(1));
    });

    test('a scheme change resumes the migrated slot on the same site', () async {
      final old = History(_item(1), 1, 'plugin', DateTime(2026), '/show', 'EP1',
          episodePageUrl: 'http://a.test/play/1');
      old.progresses[1] = Progress(1, 0, 67000);
      await importHistory(historiesBox, old);
      final row = historiesBox.values.single;
      const base = 'https://a.test';
      final page = row.savedPage(base, '$base/play/1');
      expect(page, old.episodePageUrl);
      expect(testRepository().findProgress(old.bangumiItem, 'plugin', 1,
          source: '/show', episodePageUrl: page!)?.progress.inSeconds, 67);
      expect(row.savedPage(base, 'https://b.test/play/1'), isNull);
      expect(row.savedPage(base, '$base:8443/play/1'), isNull);
    });

    test('season progress survives domain changes, reordering and restart',
        () async {
      final repository = testRepository();
      final item = _item(1);
      Future<void> watch(String season, String page, int number, int seconds) =>
          repository.updateHistory(
              identity: PlaybackHistoryIdentity.online(
                  bangumiItem: item,
                  pluginName: 'sorani',
                  episodeNumber: number,
                  episodeTitle: 'EP$number',
                  road: 0,
                  onlineBangumiSrc: season,
                  sourceTitle: season,
                  episodePageUrl: page),
              progress: Duration(seconds: seconds));
      const before = 'http://old.test';
      const after = 'https://new.test';
      final old = ruleRelativeUrl(before, '$before/season/1/');
      final current = ruleRelativeUrl(after, '$after/season/1');
      await watch(old, ruleRelativeUrl(before, '$before/a'), 1, 600);
      await watch('/season/2', '/b', 1, 180);
      final second = repository.getHistory('sorani', item, source: '/season/2')!;
      expect(second.lastProgress!.progress.inSeconds, 180);
      expect(DownloadRecord.keyFor(1, 'sorani', old),
          DownloadRecord.keyFor(1, 'sorani', current));
      Progress? find(int episode, String page) => repository.findProgress(
        item, 'sorani', episode, source: current, episodePageUrl: page,
      );
      expect(find(1, '/inserted'), isNull);
      expect(find(2, ruleRelativeUrl(after, '$after/a/'))?.progress.inSeconds, 600);
      expect(find(2, ruleRelativeUrl(after, '$before/a')), isNull);
      await watch(current, '/inserted', 1, 8);
      await watch(current, '/a/', 2, 610);
      final first = repository.getHistory('sorani', item, source: current)!;
      expect(first.episodePageUrl, '/a/');
      expect(first.progresses.length, 2);
      final roads = [
        Road(
            name: 'replacement',
            data: ['/inserted', 'https://new.test/a'],
            identifier: ['New', 'Episode 1'])
      ];
      expect(Road.locatePage(roads, first.episodePageUrl, 1, baseUrl: after),
          (road: 0, episode: 2));
      expect(Road.locatePage(roads, '/gone', 0), isNull);
      expect(Road.locatePage([...roads, ...roads], '/a', 2, baseUrl: after), isNull);
      await repository.deleteHistory(second);
      await historiesBox.close();
      historiesBox = await Hive.openBox<History>('histories');
      expect(historiesBox.values.single.lastProgress!.progress.inSeconds, 610);
    });

    test(
      'Hive import only attributes the last page and can be retried',
      () async {
        final h = History(
          _item(7),
          2,
          'sorani',
          DateTime.fromMillisecondsSinceEpoch(300),
          '/season2',
          'EP2',
          episodePageUrl: '/season2/ep2/',
        )..progresses = {
            1: Progress(1, 0, 100, updatedAtMs: 100),
            2: Progress(2, 0, 200, updatedAtMs: 300),
          };
        final key = History.legacyKey(h.adapterName, h.bangumiItem);
        await GStorage.discardHistoryBackup(historiesBox);
        await historiesBox.put(key, h);
        await GStorage.migrateHistoryBox(historiesBox);
        final backup = File('${historiesBox.path}.v1.bak');
        final original = await backup.readAsBytes();
        await historiesBox.put(key, h);
        await importHistory(historiesBox, h);
        await GStorage.migrateHistoryBox(historiesBox);
        expect(await backup.readAsBytes(), original);
        await GStorage.migrateHistoryBox(historiesBox, atStartup: true);
        expect(await backup.exists(), isFalse);
        expect(historiesBox.length, 2);
        final scoped = historiesBox.values.singleWhere((h) => h.usesPages);
        expect(scoped.episodePageUrl, '/season2/ep2/');
        expect(scoped.progresses.keys, ['page:/season2/ep2']);
        final legacy = historiesBox.values.singleWhere((h) => !h.usesPages);
        expect(legacy.progresses.keys, [1]);
        expect(legacy.episodePageUrl, isEmpty);
      },
    );

    test('scopedKey normalizes entryKind before selecting source group', () {
      final item = _item(9);
      final expected = History.scopedKey(
        'plugin',
        item,
        HistoryEntryKind.online,
        source: '/season/1',
        identityVersion: History.sourceIdentity,
      );
      expect(
        History.scopedKey(
          'plugin',
          item,
          '',
          source: '/season/1',
          identityVersion: History.sourceIdentity,
        ),
        expected,
      );
      expect(
        History.scopedKey(
          'plugin',
          item,
          'ONLINE',
          source: '/season/1',
          identityVersion: History.sourceIdentity,
        ),
        expected,
      );
    });

    test('does not record history when private mode is enabled', () async {
      privateMode = true;
      final repository = HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: _noopHistorySync,
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );
      final item = _item(3);

      await repository.updateHistory(
        identity: PlaybackHistoryIdentity.online(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 1,
          episodeTitle: 'EP1',
          road: 0,
          onlineBangumiSrc: 'https://example.com/source',
          episodePageUrl: '/online/1',
        ),
        progress: const Duration(seconds: 10),
      );

      expect(historiesBox.values, isEmpty);
      expect(
          repository.getHistory('plugin', item,
              source: 'https://example.com/source'),
          isNull);
    });

    test('stores zero progress when position is near the end of the video',
        () async {
      final repository = HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: _noopHistorySync,
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );
      final item = _item(5);
      final identity = PlaybackHistoryIdentity.online(
        bangumiItem: item,
        pluginName: 'plugin',
        episodeNumber: 1,
        episodeTitle: 'EP1',
        road: 0,
        onlineBangumiSrc: 'https://example.com/source',
        episodePageUrl: '/online/1',
      );

      await repository.updateHistory(
        identity: identity,
        progress: const Duration(minutes: 23, seconds: 57),
        duration: const Duration(minutes: 24),
      );
      var history = repository.getHistory('plugin', item,
          source: 'https://example.com/source');
      expect(history!.lastProgress!.progress, Duration.zero);

      await repository.updateHistory(
        identity: identity,
        progress: const Duration(minutes: 20),
        duration: const Duration(minutes: 24),
      );
      history = repository.getHistory('plugin', item,
          source: 'https://example.com/source');
      expect(history!.lastProgress!.progress, const Duration(minutes: 20));

      await repository.updateHistory(
        identity: identity,
        progress: const Duration(minutes: 23, seconds: 57),
      );
      history = repository.getHistory('plugin', item,
          source: 'https://example.com/source');
      expect(
        history!.lastProgress!.progress,
        const Duration(minutes: 23, seconds: 57),
      );
    });

    test('serializes repository writes with snapshot reconciliation', () async {
      final appendStarted = Completer<void>();
      final allowAppendToFinish = Completer<void>();
      final repository = HistoryRepository(
        historiesBox: historiesBox,
        privateModeReader: () => privateMode,
        progressSyncAppender: ({
          required history,
          required episode,
          required road,
          required progressMs,
          required updatedAt,
        }) async {
          appendStarted.complete();
          await allowAppendToFinish.future;
        },
        deleteSyncAppender: _noopDeleteSync,
        clearSyncAppender: _noopClearSync,
      );
      final item = _item(4);

      final update = repository.updateHistory(
        identity: PlaybackHistoryIdentity.online(
          bangumiItem: item,
          pluginName: 'plugin',
          episodeNumber: 1,
          episodeTitle: 'EP1',
          road: 0,
          onlineBangumiSrc: 'https://example.com/source',
          episodePageUrl: '/online/1',
        ),
        progress: const Duration(seconds: 10),
      );
      await appendStarted.future;

      var reconciliationStarted = false;
      final reconciliation = HistoryStorageCoordinator().run(() async {
        reconciliationStarted = true;
      });
      await Future<void>.delayed(Duration.zero);
      expect(reconciliationStarted, isFalse);

      allowAppendToFinish.complete();
      await update;
      await reconciliation;
      expect(reconciliationStarted, isTrue);
    });
  });
}

Future<void> _noopHistorySync({
  required History history,
  required int episode,
  required int road,
  required int progressMs,
  required int updatedAt,
}) async {}

Future<void> _noopDeleteSync(History history) async {}

Future<void> _noopClearSync() async {}

void _registerAdapters() {
  if (!Hive.isAdapterRegistered(1)) {
    Hive.registerAdapter(HistoryAdapter());
  }
  if (!Hive.isAdapterRegistered(2)) {
    Hive.registerAdapter(ProgressAdapter());
  }
  if (!Hive.isAdapterRegistered(3)) {
    Hive.registerAdapter(BangumiItemAdapter());
  }
  if (!Hive.isAdapterRegistered(6)) {
    Hive.registerAdapter(BangumiTagAdapter());
  }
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
