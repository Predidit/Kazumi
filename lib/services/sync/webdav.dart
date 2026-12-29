import 'dart:io';
import 'package:dio/dio.dart';
import 'package:webdav_client/webdav_client.dart' as webdav;
import 'package:path_provider/path_provider.dart';
import 'package:kazumi/modules/history/history_sync.dart';
import 'package:kazumi/modules/danmaku/danmaku_shield_sync.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_change_module.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';
import 'package:kazumi/services/sync/webdav_remote_file_commit.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/utils/async_single_flight.dart';

class WebDav {
  static const String _syncRootPath = '/kazumiSync';
  static const String _legacyHistoryRoot = '$_syncRootPath/history';
  static const String _historyRootPath = '$_syncRootPath/history-v2';
  static const String _historyChangesPath = '$_historyRootPath/changes';
  static const String _checkpointsPath = '$_historyRootPath/checkpoints';
  static final _historyDeviceFile = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jsonl?$',
  );
  static const String _danmakuShieldPath = '$_syncRootPath/danmakuShield';

  late String webDavURL;
  late String webDavUsername;
  late String webDavPassword;
  late Directory webDavLocalTempDirectory;
  late webdav.Client client;

  bool initialized = false;
  static const Duration _staleRunDirectoryAge = Duration(hours: 24);

  final AsyncSingleFlight<void> _historySyncSingleFlight =
      AsyncSingleFlight<void>();
  final AsyncSerialQueue _webDavOperationQueue = AsyncSerialQueue();
  final WebDavRemoteFileCommitter _remoteFileCommitter =
      const WebDavRemoteFileCommitter();

  bool get isHistorySyncing => _historySyncSingleFlight.isRunning;

  WebDav._internal();
  static final WebDav _instance = WebDav._internal();
  factory WebDav() => _instance;

  Future<void> init() => _runWebDavExclusive(_init);

  Future<void> _init() async {
    initialized = false;
    var directory = await getApplicationSupportDirectory();
    webDavLocalTempDirectory = Directory('${directory.path}/webdavTemp');
    webDavURL = GStorage.getSetting(SettingsKeys.webDavURL);
    webDavUsername = GStorage.getSetting(SettingsKeys.webDavUsername);
    webDavPassword = GStorage.getSetting(SettingsKeys.webDavPassword);
    if (webDavURL.isEmpty) {
      throw Exception('请先填写WebDAV URL');
    }
    client = webdav.newClient(
      webDavURL,
      user: webDavUsername,
      password: webDavPassword,
      debug: false,
    );
    client.setHeaders({'accept-charset': 'utf-8'});
    client.c.options.contentType = 'application/octet-stream';
    // WdDio sets validateStatus to always true, so 401 responses enter onResponse.
    client.c.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          normalizeWebDavAuthenticateHeaders(response.headers);
          handler.next(response);
        },
      ),
    );
    try {
      await client.ping();
      await _ensureRemoteDirectory(_syncRootPath);
      await _ensureLocalTempDirectory();
      initialized = true;
      KazumiLogger().i('WebDav: webDav backup directory ready');
    } catch (e) {
      KazumiLogger().e('WebDav: WebDAV ping failed', error: e);
      rethrow;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (enabled && !initialized) await init();
    if (!enabled) {
      // Collection sync reads its own flag independently of the master switch.
      await GStorage.putSetting(SettingsKeys.webDavEnableHistory, false);
      await GStorage.putSetting(SettingsKeys.webDavEnableCollect, false);
      await GStorage.putSetting(SettingsKeys.webDavEnableDanmakuShield, false);
    }
    await GStorage.putSetting(SettingsKeys.webDavEnable, enabled);
  }

  Future<T> _runWebDavExclusive<T>(Future<T> Function() action) {
    return _webDavOperationQueue.run(action);
  }

  bool get isDanmakuShieldSyncEnabled =>
      GStorage.getSetting(SettingsKeys.webDavEnable) &&
      GStorage.getSetting(SettingsKeys.webDavEnableDanmakuShield);

  Future<void> syncDanmakuShield({
    required String deviceId,
    required Future<DanmakuShieldSyncState> Function(DanmakuShieldSyncState)
        merge,
  }) {
    // Queue every request: an edit during an upload needs another pass.
    return _runWebDavExclusive(() async {
      if (!isDanmakuShieldSyncEnabled) return;
      if (!initialized) await _init();
      await _ensureLocalTempDirectory();
      await _ensureRemoteDirectory(_danmakuShieldPath);
      final runDirectory =
          await webDavLocalTempDirectory.createTemp('danmaku-shield-sync-');
      try {
        var remote = DanmakuShieldSyncState();
        final entries = await client.readDir(_danmakuShieldPath);
        var index = 0;
        for (final entry in entries) {
          final name = entry.name ?? '';
          if (entry.isDir == true ||
              !RegExp(r'^[0-9a-f]{32}\.json$').hasMatch(name)) {
            continue;
          }
          final file = File('${runDirectory.path}/remote-${index++}.json');
          await client.read2File('$_danmakuShieldPath/$name', file.path);
          remote = remote.merge(
            DanmakuShieldSyncState.decode(await file.readAsString()),
          );
        }
        if (!isDanmakuShieldSyncEnabled) return;
        final merged = await merge(remote);
        final upload = File('${runDirectory.path}/local.json');
        await upload.writeAsString(merged.encode(), flush: true);
        // Per-device files prevent simultaneous uploads from losing edits.
        final destination = '$_danmakuShieldPath/$deviceId.json';
        await _publishRemoteFile(
          sourceFilePath: upload.path,
          destinationPath: destination,
        );
      } finally {
        try {
          await runDirectory.delete(recursive: true);
        } catch (e) {
          KazumiLogger()
              .w('WebDav: failed to clean danmaku shield sync files', error: e);
        }
      }
    });
  }

  Future<void> _updateBox(String boxName) async {
    var directory = await getApplicationSupportDirectory();
    final localFilePath = '${directory.path}/hive/$boxName.hive';
    final tempFilePath = '${webDavLocalTempDirectory.path}/$boxName.tmp';
    final webDavPath = '$_syncRootPath/$boxName.tmp';
    await File(localFilePath).copy(tempFilePath);
    await _publishRemoteFile(
      sourceFilePath: tempFilePath,
      destinationPath: webDavPath,
    );
    try {
      await File(tempFilePath).delete();
    } catch (_) {}
  }

  Future<void> syncHistory() {
    return _historySyncSingleFlight.run(() async {
      try {
        await _runWebDavExclusive(_syncHistory);
      } catch (e) {
        KazumiLogger().e('WebDav: history sync failed', error: e);
        rethrow;
      }
    });
  }

  Future<void> updateCollectibles() async {
    try {
      await _runWebDavExclusive(() async {
        await _updateBox('collectibles');
        if (GStorage.collectChanges.isNotEmpty) {
          await _updateBox('collectchanges');
        }
      });
    } catch (e) {
      KazumiLogger().e('WebDav: update collectibles failed', error: e);
      rethrow;
    }
  }

  Future<void> _downloadBox(String boxName) async {
    String fileName = '$boxName.tmp';
    final existingFile = File('${webDavLocalTempDirectory.path}/$fileName');
    if (await existingFile.exists()) {
      await existingFile.delete();
    }
    await client.read2File('$_syncRootPath/$fileName', existingFile.path);
  }

  Future<void> syncCollectibles() async {
    return _runWebDavExclusive(_syncCollectibles);
  }

  Future<void> _syncCollectibles() async {
    List<CollectedBangumi> remoteCollectibles = [];
    List<CollectedBangumiChange> remoteChanges = [];

    final files = await client.readDir(_syncRootPath);
    final collectiblesExists =
        files.any((file) => file.name == 'collectibles.tmp');
    final changesExists =
        files.any((file) => file.name == 'collectchanges.tmp');
    if (!collectiblesExists && !changesExists) {
      await _updateBox('collectibles');
      if (GStorage.collectChanges.isNotEmpty) {
        await _updateBox('collectchanges');
      }
      return;
    }

    List<Future<void>> downloadFutures = [];
    if (collectiblesExists) {
      downloadFutures.add(_downloadBox('collectibles').catchError((e) {
        KazumiLogger().e('WebDav: download collectibles failed', error: e);
        throw Exception('WebDav: download collectibles failed');
      }));
    }
    if (changesExists) {
      downloadFutures.add(_downloadBox('collectchanges').catchError((e) {
        KazumiLogger().e('WebDav: download collectchanges failed', error: e);
        throw Exception('WebDav: download collectchanges failed');
      }));
    }
    if (downloadFutures.isNotEmpty) {
      await Future.wait(downloadFutures);
    }
    try {
      if (collectiblesExists) {
        remoteCollectibles = await GStorage.getCollectiblesFromFile(
            '${webDavLocalTempDirectory.path}/collectibles.tmp');
      }
      if (changesExists) {
        remoteChanges = await GStorage.getCollectChangesFromFile(
            '${webDavLocalTempDirectory.path}/collectchanges.tmp');
      }
    } catch (e) {
      KazumiLogger().e('WebDav: get collectibles failed', error: e);
      throw Exception('WebDav: get collectibles from file failed');
    }
    if (remoteChanges.isNotEmpty || remoteCollectibles.isNotEmpty) {
      await GStorage.patchCollectibles(remoteCollectibles, remoteChanges);
    }
    await _updateBox('collectibles');
    if (GStorage.collectChanges.isNotEmpty) {
      await _updateBox('collectchanges');
    }
  }

  Future<void> _syncHistory() async {
    await _ensureHistoryStorage();
    final historySync = HistorySyncService();
    final deviceId = await historySync.getDeviceId();
    final runDirectory = await _createHistorySyncRunDirectory();

    try {
      final downloads = await _downloadHistorySyncFiles(
        runDirectory: runDirectory,
        deviceId: deviceId,
      );
      var remoteSnapshot = HistorySyncSnapshot.empty();
      final checkpoints = await client.readDir(_checkpointsPath);
      var hasOwnCheckpoint = false;
      var needsCheckpoint = true;
      for (final checkpoint in checkpoints) {
        final name = checkpoint.name ?? '';
        if (checkpoint.isDir == true ||
            !name.endsWith('.json') ||
            !_historyDeviceFile.hasMatch(name)) {
          continue;
        }
        final own = name == '$deviceId.json';
        if (own) hasOwnCheckpoint = true;
        final merged = await _readHistorySnapshot(
          historySync,
          '$_checkpointsPath/$name',
          File('${runDirectory.path}/$name'),
          destination: remoteSnapshot,
          own: own,
        );
        if (merged != null) {
          remoteSnapshot = merged;
          if (own) needsCheckpoint = false;
        }
      }
      var legacyLogs = const <LegacyHistoryLog>[];
      // A damaged local checkpoint still proves that v1 was already imported.
      // Known limitation: if checkpoint MOVE succeeds before local `.imported`
      // markers are written (or marker writes fail), subsequent syncs skip
      // legacyLogsForImport and retireLegacyLogs leaves those unconfirmed files
      // in webdavTemp/, so switching servers later can replay them.
      if (!hasOwnCheckpoint) {
        legacyLogs = await historySync.legacyLogsForImport(runDirectory);
        final legacy = await _readLegacyHistory(
          historySync,
          runDirectory,
          deviceId,
          legacyLogs.map((log) => log.snapshot),
        );
        remoteSnapshot = legacy.importInto(remoteSnapshot);
      }
      final localBatch = await historySync.prepareLocalLogs(
        runDirectory: runDirectory,
        forceCheckpoint: needsCheckpoint || downloads.currentDeviceLogOversized,
      );
      final mergedRemoteSnapshot = await _mergeRemoteHistoryEventFiles(
        historySync: historySync,
        snapshot: remoteSnapshot,
        eventFiles: downloads.eventFiles,
      );
      // Salvage interrupted local writes; reject malformed remote files as a whole.
      final mergedFromFiles = await historySync.mergeEventFiles(
        snapshot: mergedRemoteSnapshot,
        eventFiles: localBatch.files,
        inMemoryEvents: await historySync.buildLocalStateEvents(),
        tolerateMalformedLines: true,
      );

      final mergedSnapshot = await historySync.reconcileAndApplySnapshot(
        mergedFromFiles,
      );

      if (localBatch.shouldCheckpoint) {
        final snapshotFile = File(
          '${runDirectory.path}${Platform.pathSeparator}snapshot.json',
        );
        await historySync.writeSnapshotFile(mergedSnapshot, snapshotFile);
        // History requires an overwriting MOVE. Never unlink the previous
        // checkpoint before the server has accepted its replacement.
        await _publishRemoteFile(
          sourceFilePath: snapshotFile.path,
          destinationPath: '$_checkpointsPath/$deviceId.json',
          deleteBeforeMove: false,
        );
        await historySync.completeCheckpoint(localBatch, legacyLogs: legacyLogs);
        await _removeDeviceHistoryChanges(deviceId);
      } else {
        final uploadFile = await historySync.copyActiveLogForUpload(
          runDirectory,
        );
        if (uploadFile != null) {
          await _publishRemoteFile(
            sourceFilePath: uploadFile.path,
            destinationPath: '$_historyChangesPath/$deviceId.jsonl',
            deleteBeforeMove: false,
          );
        }
      }
      await historySync.retireLegacyLogs();
    } finally {
      try {
        if (await runDirectory.exists()) {
          await runDirectory.delete(recursive: true);
        }
      } catch (e) {
        KazumiLogger().w(
          'WebDav: failed to clean history sync temp directory',
          error: e,
        );
      }
    }
  }

  Future<HistorySyncSnapshot?> _readHistorySnapshot(
    HistorySyncService service,
    String remotePath,
    File local, {
    HistorySyncSnapshot? destination,
    bool own = false,
  }) async {
    try {
      await client.read2File(remotePath, local.path);
    } catch (error) {
      // Do not overwrite an unreadable local checkpoint or mark an interrupted
      // v1 download as imported. Other devices can be retried on the next sync.
      if (own || destination == null) rethrow;
      KazumiLogger().w('WebDav: cannot read $remotePath', error: error);
      return null;
    }
    try {
      final snapshot = await service.readSnapshotFile(local);
      return destination == null ? snapshot : snapshot.importInto(destination);
    } catch (error, stackTrace) {
      if (own && error is UnsupportedError) rethrow;
      KazumiLogger().w(
        'WebDav: skipping invalid history snapshot $remotePath',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  /// Read-only import. Old clients continue to own the v1 directory.
  ///
  /// Known limitation: remote v1 snapshots, remote v1 logs, and local v1 logs
  /// are folded into one v1 `History` before `migrateHistory` runs. During a
  /// staggered multi-device upgrade, an unsynced newer episode on this device
  /// can replace `lastWatchEpisode` and push an episode that another device
  /// already deleted under `v2::` into `archive::`, bypassing that `v2::`
  /// tombstone (a `clearAll` barrier still suppresses it). We intentionally do
  /// not widen `v2::` deletions to `archive::`, because numeric archive slots
  /// cannot distinguish seasons.
  Future<HistorySyncSnapshot> _readLegacyHistory(
    HistorySyncService service,
    Directory runDirectory,
    String deviceId,
    Iterable<File> localLogs,
  ) async {
    final entries = await client.readDir(_syncRootPath);
    var snapshot = HistorySyncSnapshot.empty();
    if (entries.any((file) => file.name == 'history')) {
      final directory = await Directory('${runDirectory.path}/v1').create();
      final contents = await client.readDir(_legacyHistoryRoot);
      if (contents.any((file) => file.name == 'snapshot.json')) {
        final file = File('${directory.path}/snapshot.json');
        snapshot =
            await _readHistorySnapshot(
              service,
              '$_legacyHistoryRoot/snapshot.json',
              file,
            ) ??
            snapshot;
      }
      if (contents.any((file) => file.name == 'changes')) {
        final logs = await _downloadHistorySyncFiles(
          runDirectory: directory,
          deviceId: deviceId,
          changesPath: '$_legacyHistoryRoot/changes',
        );
        snapshot = await _mergeRemoteHistoryEventFiles(
          historySync: service,
          snapshot: snapshot,
          eventFiles: logs.eventFiles,
          quarantine: false,
        );
      }
    }
    if (snapshot.histories.isEmpty &&
        snapshot.deletedVersions.isEmpty &&
        snapshot.clearVersion == null &&
        entries.any((f) => f.name == 'histories.tmp')) {
      final file = File('${runDirectory.path}/histories.tmp');
      await client.read2File('$_syncRootPath/histories.tmp', file.path);
      try {
        snapshot = HistorySyncSnapshot.fromHistories(
          await GStorage.readHistoryBackup(file.path),
        );
      } catch (error, stackTrace) {
        if (error is FileSystemException) rethrow;
        KazumiLogger().w(
          'WebDav: skipping invalid legacy histories.tmp',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    return service.mergeEventFiles(
      snapshot: snapshot,
      eventFiles: localLogs,
      inMemoryEvents: const [],
      tolerateMalformedLines: true,
    );
  }

  Future<HistorySyncSnapshot> _mergeRemoteHistoryEventFiles({
    required HistorySyncService historySync,
    required HistorySyncSnapshot snapshot,
    required List<_DownloadedHistoryEventFile> eventFiles,
    bool quarantine = true,
  }) async {
    final eventFilesByPath = {
      for (final eventFile in eventFiles)
        eventFile.localFile.path: eventFile.remoteName,
    };
    return historySync.mergeRemoteEventFiles(
      snapshot: snapshot,
      eventFiles: eventFiles.map((eventFile) => eventFile.localFile),
      onInvalidFile: (file, error, stackTrace) async {
        final remoteName = eventFilesByPath[file.path]!;
        KazumiLogger().w(
          'WebDav: invalid remote history event log $remoteName, skipping',
          error: error,
          stackTrace: stackTrace,
        );
        if (quarantine) await _quarantineRemoteHistoryEventFile(remoteName);
      },
    );
  }

  Future<Directory> _createHistorySyncRunDirectory() async {
    await _cleanupStaleHistorySyncRunDirectories();
    return webDavLocalTempDirectory.createTemp('history-sync-run-');
  }

  Future<void> _cleanupStaleHistorySyncRunDirectories() async {
    await _ensureLocalTempDirectory();
    final staleBefore = DateTime.now().subtract(_staleRunDirectoryAge);
    await for (final entity
        in webDavLocalTempDirectory.list(followLinks: false)) {
      if (entity is! Directory) {
        continue;
      }
      final name = entity.path.split(Platform.pathSeparator).last;
      if (!name.startsWith('history-sync-run-')) {
        continue;
      }
      try {
        final stat = await entity.stat();
        // A recent directory may belong to another running Kazumi process.
        if (stat.modified.isAfter(staleBefore)) {
          continue;
        }
        await entity.delete(recursive: true);
      } catch (e) {
        KazumiLogger().w(
          'WebDav: failed to remove stale history sync directory $name',
          error: e,
        );
      }
    }
  }

  Future<_HistorySyncDownloads> _downloadHistorySyncFiles({
    required Directory runDirectory,
    required String deviceId,
    String changesPath = _historyChangesPath,
  }) async {
    final eventFiles = <_DownloadedHistoryEventFile>[];
    var currentDeviceLogOversized = false;
    final changeEntries = await client.readDir(changesPath);
    var index = 0;
    for (final entry in changeEntries) {
      final name = entry.name ?? '';
      if (entry.isDir == true ||
          !_historyDeviceFile.hasMatch(name) ||
          !name.endsWith('.jsonl') ||
          entry.size == 0) {
        continue;
      }
      final localFile = File(
        '${runDirectory.path}${Platform.pathSeparator}'
        'remote-events-${index++}.jsonl',
      );
      await client.read2File('$changesPath/$name', localFile.path);
      if (name == '$deviceId.jsonl' &&
          await localFile.length() >
              HistorySyncService.checkpointLogThresholdBytes) {
        currentDeviceLogOversized = true;
      }
      eventFiles.add(
        _DownloadedHistoryEventFile(
          remoteName: name,
          localFile: localFile,
        ),
      );
    }

    return _HistorySyncDownloads(
      eventFiles: eventFiles,
      currentDeviceLogOversized: currentDeviceLogOversized,
    );
  }

  Future<void> _publishRemoteFile({
    required String sourceFilePath,
    required String destinationPath,
    bool deleteBeforeMove = true,
  }) async {
    await _remoteFileCommitter.replaceFile(
      sourceFilePath: sourceFilePath,
      temporaryPath: '$destinationPath.cache',
      deleteBeforeMove: deleteBeforeMove,
      destinationPath: destinationPath,
      remove: (path) => client.remove(path),
      uploadFromFile: (sourceFilePath, remotePath) =>
          client.writeFromFile(sourceFilePath, remotePath),
      rename: (sourcePath, targetPath) =>
          client.rename(sourcePath, targetPath, true),
      exists: _remoteEntryExists,
    );
  }

  Future<void> _removeDeviceHistoryChanges(String deviceId) async {
    final remotePath = '$_historyChangesPath/$deviceId.jsonl';
    try {
      await client.remove(remotePath);
    } catch (e) {
      KazumiLogger().w(
        'WebDav: failed to remove checkpointed device history log',
        error: e,
      );
    }
  }

  Future<void> _quarantineRemoteHistoryEventFile(String remoteName) {
    final sourcePath = '$_historyChangesPath/$remoteName';
    final quarantinePath = '$sourcePath.invalid.'
        '${DateTime.now().millisecondsSinceEpoch}';
    return _quarantineRemoteFile(
      sourcePath: sourcePath,
      quarantinePath: quarantinePath,
      description: 'history event log $remoteName',
    );
  }

  Future<void> _ensureHistoryStorage() async {
    await _ensureLocalTempDirectory();
    await _ensureRemoteDirectory(_syncRootPath);
    await _ensureRemoteDirectory(_historyRootPath);
    await _ensureRemoteDirectory(_historyChangesPath);
    await _ensureRemoteDirectory(_checkpointsPath);
  }

  Future<void> _ensureLocalTempDirectory() async {
    if (!await webDavLocalTempDirectory.exists()) {
      await webDavLocalTempDirectory.create(recursive: true);
    }
  }

  Future<void> _ensureRemoteDirectory(String path) async {
    try {
      await client.mkdir(path);
    } catch (e) {
      if (!await _remoteEntryExists(path)) {
        rethrow;
      }
    }
  }

  Future<bool> _remoteEntryExists(String path) async {
    final normalized = path.endsWith('/') && path.length > 1
        ? path.substring(0, path.length - 1)
        : path;
    final index = normalized.lastIndexOf('/');
    final parent = index <= 0 ? '/' : normalized.substring(0, index);
    final name = normalized.substring(index + 1);
    try {
      final files = await client.readDir(parent);
      return files.any((file) => file.name == name);
    } catch (_) {
      return false;
    }
  }

  Future<void> _quarantineRemoteFile({
    required String sourcePath,
    required String quarantinePath,
    required String description,
  }) async {
    try {
      await client.rename(
        sourcePath,
        quarantinePath,
        false,
      );
      KazumiLogger().w(
        'WebDav: moved invalid $description to $quarantinePath',
      );
    } catch (e, stackTrace) {
      KazumiLogger().w(
        'WebDav: failed to quarantine invalid $description',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> ping() async {
    try {
      await client.ping();
    } catch (e) {
      KazumiLogger().e('WebDav: WebDav ping failed', error: e);
      rethrow;
    }
  }
}

class _HistorySyncDownloads {
  const _HistorySyncDownloads({
    required this.eventFiles,
    required this.currentDeviceLogOversized,
  });

  final List<_DownloadedHistoryEventFile> eventFiles;
  final bool currentDeviceLogOversized;
}

class _DownloadedHistoryEventFile {
  const _DownloadedHistoryEventFile({
    required this.remoteName,
    required this.localFile,
  });

  final String remoteName;
  final File localFile;
}

final RegExp _digestAlgorithmPattern = RegExp(
  r'(?:^|,|\s)algorithm\s*=\s*"?([^",\s]+)"?',
  caseSensitive: false,
);

bool _hasAuthScheme(String header, String scheme) {
  final lower = header.trimLeft().toLowerCase();
  return lower == scheme ||
      lower.startsWith('$scheme ') ||
      lower.startsWith('$scheme\t');
}

bool _isSupportedDigestChallenge(String header) {
  if (!_hasAuthScheme(header, 'digest')) return false;
  final algorithm = _digestAlgorithmPattern.firstMatch(header)?.group(1);
  // webdav_client only implements MD5 and MD5-sess digest hashing.
  return algorithm == null || algorithm == 'MD5' || algorithm == 'MD5-sess';
}

// Pick one challenge for Dio Headers.value instead of comma-joining, which
// lets a trailing realm overwrite the Digest realm in webdav_client. Only
// multi-header responses are collapsed; single-line folded headers stay as-is.
String _selectWebDavAuthenticateHeader(List<String> values) {
  for (final value in values) {
    if (_isSupportedDigestChallenge(value)) return value;
  }
  for (final value in values) {
    if (_hasAuthScheme(value, 'basic')) return value;
  }
  for (final value in values) {
    if (_hasAuthScheme(value, 'digest')) return value;
  }
  return values.first;
}

void normalizeWebDavAuthenticateHeaders(Headers headers) {
  final values = headers[Headers.wwwAuthenticateHeader];
  if (values == null || values.length <= 1) return;
  headers.set(
    Headers.wwwAuthenticateHeader,
    _selectWebDavAuthenticateHeader(values),
  );
}
