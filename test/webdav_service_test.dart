import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/danmaku/danmaku_shield_sync.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/repositories/danmaku_shield_repository.dart';
import 'package:kazumi/repositories/history_repository.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/sync/danmaku_shield_sync_service.dart';
import 'package:kazumi/services/sync/webdav.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:webdav_client/webdav_client.dart' as webdav;

void main() {
  const deviceA = 'aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa';
  const deviceB = 'bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb';
  const deviceC = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  final webDav = WebDav();
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp('kazumi_webdav_test_');
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.resetSettings(SettingsKeys.byGroup(SettingGroup.webdav));
    await GStorage.resetSettings([
      SettingsKeys.danmakuShieldSyncDeviceId,
      SettingsKeys.danmakuShieldSyncState,
      SettingsKeys.danmakuShieldSyncCorruptState,
    ]);
    await GStorage.shieldList.clear();
    webDav.initialized = false;
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    expect(
        directory.absolute.path.startsWith(Directory.systemTemp.absolute.path),
        isTrue);
    expect(directory.uri.pathSegments.where((part) => part.isNotEmpty).last,
        startsWith('kazumi_webdav_test_'));
    await directory.delete(recursive: true);
  });

  test('disabling WebDAV clears all dependent flags', () async {
    await GStorage.putSetting(SettingsKeys.webDavEnable, true);
    await GStorage.putSetting(SettingsKeys.webDavEnableHistory, true);
    await GStorage.putSetting(SettingsKeys.webDavEnableCollect, true);
    await GStorage.putSetting(SettingsKeys.webDavEnableDanmakuShield, true);

    await webDav.setEnabled(false);

    expect(GStorage.getSetting(SettingsKeys.webDavEnable), isFalse);
    expect(GStorage.getSetting(SettingsKeys.webDavEnableHistory), isFalse);
    expect(GStorage.getSetting(SettingsKeys.webDavEnableCollect), isFalse);
    expect(
        GStorage.getSetting(SettingsKeys.webDavEnableDanmakuShield), isFalse);
  });

  test('failed WebDAV initialization clears the previous connection', () async {
    webDav.initialized = true;

    await expectLater(webDav.init(), throwsException);

    expect(webDav.initialized, isFalse);
    await expectLater(webDav.setEnabled(true), throwsException);
    expect(GStorage.getSetting(SettingsKeys.webDavEnable), isFalse);
  });

  test(
    'sync retries a failed startup migration before exporting history',
    () async {
      final box = GStorage.histories;
      final row = History(
        BangumiItem.fromJson({
          'id': 1,
          'name': 'Test',
          'rating': {},
          'images': {},
        }),
        1,
        'rule',
        DateTime(2026),
        '/series',
        'EP1',
        episodePageUrl: '/ep1',
      )..progresses[1] = Progress(1, 0, 600000);
      await box.put(row.key, row);
      final obstacle = await Directory('${box.path}.v1.bak.tmp').create();
      final service = HistorySyncService();
      await expectLater(
        service.buildLocalStateEvents(),
        throwsA(isA<FileSystemException>()),
      );
      expect(box.get(row.key)?.identityVersion, History.legacyIdentity);
      await obstacle.delete();
      final events = await service.buildLocalStateEvents();
      expect(events, isNotEmpty);
      expect(
        events.every(
          (event) => event.identityVersion == History.sourceIdentity,
        ),
        isTrue,
      );
      expect(box.values.single.lastProgress?.progress.inSeconds, 600);
      final backup = File('${box.path}.v1.bak');
      expect(await backup.exists(), isTrue);
      final repo = HistoryRepository();
      await repo.deleteHistory(box.values.single);
      expect(await backup.exists(), isFalse);
      await box.put(row.key, row);
      await GStorage.migrateHistoryBox(box);
      expect(await backup.exists(), isTrue);
      final partial = await backup.copy('${backup.path}.tmp');
      await repo.clearAllHistories();
      expect(await backup.exists(), isFalse);
      expect(await partial.exists(), isFalse);
      expect(box.isEmpty, isTrue);
    },
  );

  test('local deletes remain available without a writable sync log', () async {
    final previous = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = previous);
    PathProviderPlatform.instance = _TestPaths('${directory.path}/offline');
    await GStorage.putSetting(SettingsKeys.historySyncDeviceId, '');
    final repo = HistoryRepository();
    final row = History(
      BangumiItem.fromJson({
        'id': 1,
        'name': 'Test',
        'rating': {},
        'images': {},
      }),
      1,
      'rule',
      DateTime(2026),
      '/series',
      'EP1',
      identityVersion: History.sourceIdentity,
      episodePageUrl: '/ep1',
    );
    final log = await HistorySyncService().localChangeLogFile();
    await GStorage.histories.put(row.key, row);
    await repo.deleteHistory(row);
    expect(GStorage.histories.isEmpty, isTrue);
    expect(GStorage.getSetting(SettingsKeys.historySyncDeviceId), isEmpty);
    expect(await log.exists(), isFalse);

    await GStorage.putSetting(SettingsKeys.historySyncDeviceId, deviceA);
    await Directory(log.path).create(recursive: true);
    await GStorage.histories.put(row.key, row);
    await repo.deleteHistory(row);
    expect(GStorage.histories.isEmpty, isTrue);
    await GStorage.histories.put(row.key, row);
    await repo.clearAllHistories();
    expect(GStorage.histories.isEmpty, isTrue);

    await GStorage.putSetting(SettingsKeys.webDavEnable, true);
    await GStorage.putSetting(SettingsKeys.webDavEnableHistory, true);
    await GStorage.histories.put(row.key, row);
    await expectLater(
      repo.deleteHistory(row),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
      repo.clearAllHistories(),
      throwsA(isA<FileSystemException>()),
    );
    expect(GStorage.histories.containsKey(row.key), isTrue);
    await GStorage.histories.clear();
  });

  test(
    'history v2 imports each upgrading device once and retries a failed MOVE',
    () async {
      const v1 = '/kazumiSync/history';
      const v2 = '/kazumiSync/history-v2';
      final client = _MemoryWebDavClient();
      // Keep v1 fixtures independent of the serializer used by current clients.
      const item = {'id': 1, 'type': 2};
      const snapshotPath = '$v1/snapshot.json';
      final firstSnapshot = jsonEncode({
        'schemaVersion': 1,
        'generatedAt': 100,
        'histories': [
          {
            'bangumiItem': item,
            'adapterName': 'sorani',
            'entryKind': 'online',
            'lastWatchTime': 100,
            'lastWatchEpisode': 1,
            'lastWatchEpisodeName': 'EP1',
            'lastSrc': 'A',
            'episodePageUrl': '/A/1',
            'progresses': {
              '1': {
                'episode': 1,
                'road': 0,
                'progressMs': 100,
                'updatedAtMs': 100,
              },
            },
          },
        ],
        'itemVersions': {'sorani1::online': '0000000000000100|old-a:2'},
        'progressVersions': {
          'sorani1::online': {'1': '0000000000000100|old-a:1'},
        },
        'deletedVersions': {},
      });
      client.files[snapshotPath] = firstSnapshot;
      await client.mkdir(v1);
      await client.mkdir('$v1/changes');
      final originalPaths = PathProviderPlatform.instance;
      addTearDown(() => PathProviderPlatform.instance = originalPaths);
      await GStorage.putSetting(SettingsKeys.webDavEnable, true);
      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, true);
      Future<void> device(String id) async {
        final root = await Directory(
          '${directory.path}/$id',
        ).create(recursive: true);
        PathProviderPlatform.instance = _TestPaths(root.path);
        await GStorage.histories.clear();
        await GStorage.putSetting(SettingsKeys.historySyncDeviceId, id);
        webDav.client = client;
        webDav.webDavLocalTempDirectory = Directory('${root.path}/webdavTemp');
      }

      final invalidLog = '$v1/changes/$deviceC.jsonl';
      client.files[invalidLog] = 'truncated';
      client.files['$v2/checkpoints/$deviceC.json'] = '{';
      client.files['$v2/checkpoints/not-a-device.json'] = firstSnapshot;
      client.files['$v2/checkpoints/$deviceB.json'] =
          '{"schemaVersion":999,"histories":[]}';
      await device(deviceA);
      await webDav.syncHistory();
      expect(client.reads, contains(invalidLog));
      expect(client.files[invalidLog], 'truncated');
      expect(
        client.reads,
        isNot(contains('$v2/checkpoints/not-a-device.json')),
      );
      expect(GStorage.histories.values.single.lastSrc, 'A');
      expect(client.files[snapshotPath], firstSnapshot);
      const baseEvent = {
        'deviceId': 'old-b',
        'updatedAt': 200,
        'entityKey': 'sorani1::online',
        'bangumiItem': item,
        'adapterName': 'sorani',
        'episode': 1,
        'entryKind': 'online',
        'episodePageUrl': '/B/1',
      };
      final events = [
        {
          ...baseEvent,
          'eventId': 'old-b:1',
          'seq': 1,
          'op': 'upsertProgress',
          'road': 0,
          'progressMs': 200,
        },
        {
          ...baseEvent,
          'eventId': 'old-b:2',
          'seq': 2,
          'op': 'upsertWatchState',
          'lastSrc': 'B',
          'lastWatchEpisodeName': 'EP1',
          'carriesWatchState': true,
        },
      ];
      client.files.remove('$v2/checkpoints/$deviceB.json');
      client.files[snapshotPath] = '{';
      client.files['/kazumiSync/histories.tmp'] = 'bad legacy backup';
      await device(deviceB);
      final oldLog = File(
        '${webDav.webDavLocalTempDirectory.path}/history.local.jsonl',
      );
      await oldLog.parent.create(recursive: true);
      await oldLog.writeAsString(events.map(jsonEncode).join('\n'));
      client.failRename = true;
      await expectLater(webDav.syncHistory(), throwsStateError);
      expect(
        client.files.containsKey('$v2/checkpoints/$deviceB.json'),
        isFalse,
      );
      expect(
        client.files.containsKey('$v2/checkpoints/$deviceB.json.cache'),
        isFalse,
      );
      client.failRename = false;
      await webDav.syncHistory();
      expect(client.reads, contains('/kazumiSync/histories.tmp'));
      expect(client.files['/kazumiSync/histories.tmp'], 'bad legacy backup');
      client.files[snapshotPath] = firstSnapshot;
      expect(
        {
          for (final h in GStorage.histories.values)
            h.lastSrc: h.lastProgress!.progress.inMilliseconds,
        },
        {'A': 100, 'B': 200},
      );
      final removed = GStorage.histories.values.singleWhere(
        (h) => h.lastSrc == 'A',
      );
      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, false);
      await HistoryRepository().deleteHistory(removed);
      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, true);
      await webDav.syncHistory();
      await device(deviceA);
      await webDav.syncHistory();
      expect(GStorage.histories.values.single.lastSrc, 'B');
      final prior = client.files['$v2/checkpoints/$deviceA.json'];
      // Force a checkpoint while its predecessor is still published.
      final log = await HistorySyncService().localChangeLogFile();
      await log.parent.create(recursive: true);
      final pending = File(
        '${log.parent.path}/history.local.pending.interrupted.jsonl',
      );
      await pending.writeAsString('');
      client.files['$v2/checkpoints/$deviceA.json.cache'] = 'partial';
      client.failUpload = true;
      await expectLater(webDav.syncHistory(), throwsStateError);
      expect(client.files['$v2/checkpoints/$deviceA.json'], prior);
      expect(
        client.files.containsKey('$v2/checkpoints/$deviceA.json.cache'),
        isFalse,
      );
      expect(await pending.exists(), isTrue);
      client.failUpload = false;
      client.failRename = true;
      await expectLater(webDav.syncHistory(), throwsStateError);
      expect(client.files['$v2/checkpoints/$deviceA.json'], prior);
      expect(await pending.exists(), isTrue);
      expect(
        client.files.containsKey('$v2/checkpoints/$deviceA.json.cache'),
        isFalse,
      );
      client.failRename = false;
      await webDav.syncHistory();
      expect(await pending.exists(), isFalse);
      expect(GStorage.histories.values.single.lastSrc, 'B');

      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, false);
      await HistoryRepository().clearAllHistories();
      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, true);
      await webDav.syncHistory();
      // A newly upgraded device still sees the original v1 snapshot.
      client.files.remove('$v2/checkpoints/$deviceC.json');
      for (final id in [deviceC, deviceB]) {
        await device(id);
        await webDav.syncHistory();
        expect(GStorage.histories.values, isEmpty);
      }
      expect(client.files[snapshotPath], firstSnapshot);
    },
  );

  group('danmaku shield sync', () {
    late DanmakuShieldRepository repository;
    late DanmakuShieldSyncService service;
    const deviceA = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const deviceB = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
    const root = '/kazumiSync/danmakuShield';
    late _MemoryWebDavClient client;

    Future<void> switchDevice(String id, {String state = ''}) async {
      await GStorage.shieldList.clear();
      await GStorage.putSetting(SettingsKeys.danmakuShieldSyncDeviceId, id);
      await GStorage.putSetting(SettingsKeys.danmakuShieldSyncState, state);
      await repository.initialize();
    }

    DanmakuShieldSyncState uploaded(String id) =>
        DanmakuShieldSyncState.decode(client.files['$root/$id.json']!);

    setUp(() async {
      repository = DanmakuShieldRepository();
      service = DanmakuShieldSyncService(repository, webDav);
      client = _MemoryWebDavClient();
      webDav.client = client;
      webDav.initialized = true;
      webDav.webDavLocalTempDirectory =
          Directory('${directory.path}/webdavTemp');
      await GStorage.putSetting(SettingsKeys.webDavEnable, true);
      await GStorage.putSetting(SettingsKeys.webDavEnableDanmakuShield, true);
      await GStorage.putSetting(
          SettingsKeys.danmakuShieldSyncDeviceId, deviceA);
    });

    tearDown(() async {
      await service.dispose();
      await repository.dispose();
    });

    test(
        'uploads existing rules on first sync and imports them on a new device',
        () async {
      await GStorage.shieldList.putAll({'剧透': '剧透', '/广告+/': '/广告+/'});

      await service.sync();

      expect(uploaded(deviceA).rules, unorderedEquals(['剧透', '/广告+/']));
      expect(client.files.keys, ['$root/$deviceA.json']);
      await switchDevice(deviceB);
      await repository.setRule('引战', deleted: false);
      await service.sync();

      expect(
          GStorage.shieldList.values, unorderedEquals(['剧透', '/广告+/', '引战']));
      expect(uploaded(deviceB).rules, unorderedEquals(['剧透', '/广告+/', '引战']));
      expect(client.files.keys,
          unorderedEquals(['$root/$deviceA.json', '$root/$deviceB.json']));
      expect(await webDav.webDavLocalTempDirectory.list().toList(), isEmpty);
    });

    test('offline deletions propagate to stale devices and allow re-adding',
        () async {
      await repository.setRule('剧透', deleted: false);
      await service.sync();
      final stateA = GStorage.getSetting(SettingsKeys.danmakuShieldSyncState);
      await switchDevice(deviceB);
      await service.sync();

      await GStorage.putSetting(SettingsKeys.webDavEnableDanmakuShield, false);
      await repository.setRule('剧透', deleted: true);
      await service.syncIfEnabled();
      expect(uploaded(deviceB).rules, ['剧透']);
      await GStorage.putSetting(SettingsKeys.webDavEnableDanmakuShield, true);
      await service.sync();
      final stateB = GStorage.getSetting(SettingsKeys.danmakuShieldSyncState);

      await switchDevice(deviceA, state: stateA);
      await service.sync();
      expect(GStorage.shieldList.values, isEmpty);
      expect(uploaded(deviceA).entries['剧透']!.deleted, isTrue);

      await repository.setRule('剧透', deleted: false);
      await service.sync();
      await switchDevice(deviceB, state: stateB);
      await service.sync();
      expect(GStorage.shieldList.values, ['剧透']);
    });

    test('failed upload preserves local changes for retry', () async {
      await repository.setRule('广告', deleted: false);
      await service.sync();
      await repository.setRule('广告', deleted: true);
      client.failUpload = true;

      await expectLater(service.sync(), throwsStateError);

      expect(GStorage.shieldList.values, isEmpty);
      expect(uploaded(deviceA).rules, ['广告']);
      client.failUpload = false;
      await service.sync();
      expect(uploaded(deviceA).rules, isEmpty);
      expect(uploaded(deviceA).entries['广告']!.deleted, isTrue);
      expect(await webDav.webDavLocalTempDirectory.list().toList(), isEmpty);
    });

    test('invalid remote files never partially apply or overwrite data',
        () async {
      await repository.setRule('本地', deleted: false);
      final before = GStorage.getSetting(SettingsKeys.danmakuShieldSyncState);
      client.files['$root/$deviceA.json'] = DanmakuShieldSyncState([
        const DanmakuShieldSyncEntry(
            rule: '远端', updatedAt: 1, deviceId: deviceA, deleted: false),
      ]).encode();
      client.files['$root/$deviceB.json'] = '{invalid';
      final remoteBefore = Map.of(client.files);

      await expectLater(service.sync(), throwsFormatException);

      expect(GStorage.shieldList.values, ['本地']);
      expect(GStorage.getSetting(SettingsKeys.danmakuShieldSyncState), before);
      expect(client.files, remoteBefore);
      expect(await webDav.webDavLocalTempDirectory.list().toList(), isEmpty);
    });

    test('an edit during upload is included in the queued sync', () async {
      await repository.setRule('原有', deleted: false);
      final uploading = Completer<void>();
      final resume = Completer<void>();
      client.beforeUpload = () async {
        client.beforeUpload = null;
        uploading.complete();
        await resume.future;
      };
      final first = service.sync();
      await uploading.future;
      await repository.setRule('新增', deleted: false);
      await repository.setRule('原有', deleted: true);
      final second = service.sync();
      resume.complete();
      await Future.wait([first, second]);

      expect(uploaded(deviceA).rules, ['新增']);
      expect(uploaded(deviceA).entries['原有']!.deleted, isTrue);
      expect(GStorage.shieldList.values, ['新增']);
    });

    test('corrupt sync metadata does not prevent offline edits or restart',
        () async {
      const corrupt = '{"version":1,"entries":[';
      await GStorage.putSetting(SettingsKeys.webDavEnable, false);
      await GStorage.shieldList.put('旧规则', '旧规则');
      await GStorage.putSetting(SettingsKeys.danmakuShieldSyncState, corrupt);

      await repository.setRule('/广告+/', deleted: false);
      await repository.setRule('旧规则', deleted: true);
      expect(repository.getRules(), ['/广告+/']);
      expect(GStorage.getSetting(SettingsKeys.danmakuShieldSyncCorruptState),
          corrupt);

      final restarted = DanmakuShieldRepository();
      addTearDown(restarted.dispose);
      await restarted.initialize();
      expect(restarted.getRules(), ['/广告+/']);
      final saved = DanmakuShieldSyncState.decode(
          GStorage.getSetting(SettingsKeys.danmakuShieldSyncState));
      expect(saved.entries['旧规则']!.deleted, isTrue);
    });
  });
}

class _MemoryWebDavClient implements webdav.Client {
  final reads = <String>[];
  final files = <String, String>{};
  final directories = <String>{};
  bool failRename = false;
  bool failUpload = false;
  Future<void> Function()? beforeUpload;

  @override
  Future<void> mkdir(String path, [CancelToken? cancelToken]) async {
    directories.add(path);
  }

  @override
  Future<List<webdav.File>> readDir(
    String path, [
    CancelToken? cancelToken,
  ]) async {
    return [
      for (final dir in directories)
        if (dir.substring(0, dir.lastIndexOf('/')) == path)
          webdav.File(name: dir.substring(path.length + 1), isDir: true),
      for (final entry in files.entries)
        if (entry.key.substring(0, entry.key.lastIndexOf('/')) == path)
          webdav.File(
              name: entry.key.substring(path.length + 1),
              isDir: false,
              size: entry.value.length),
    ];
  }

  @override
  Future<void> read2File(String path, String savePath,
      {void Function(int, int)? onProgress, CancelToken? cancelToken}) async {
    reads.add(path);
    final contents = files[path];
    if (contents == null) throw StateError('File missing: $path');
    await File(savePath).writeAsString(contents);
  }

  @override
  Future<void> writeFromFile(String localFilePath, String path,
      {void Function(int, int)? onProgress, CancelToken? cancelToken}) async {
    await beforeUpload?.call();
    if (failUpload) throw StateError('Upload failed');
    files[path] = await File(localFilePath).readAsString();
  }

  @override
  Future<void> remove(String path, [CancelToken? cancelToken]) async {
    files.remove(path);
  }

  @override
  Future<void> rename(
    String oldPath,
    String newPath,
    bool overwrite, [
    CancelToken? cancelToken,
  ]) async {
    if (failRename) throw StateError('MOVE interrupted');
    files[newPath] = files.remove(oldPath)!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
