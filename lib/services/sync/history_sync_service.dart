import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/history/history_sync.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/history_storage_coordinator.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/utils/crypto.dart';

typedef LegacyHistoryLog = ({File snapshot, File marker, Digest digest});

class HistorySyncService {
  static const int checkpointLogThresholdBytes = 1024 * 1024;
  static const String _pendingLogPrefix = 'history.local.pending.';

  HistorySyncService._internal()
      : _applicationSupportDirectoryProvider = getApplicationSupportDirectory;

  static final HistorySyncService _instance = HistorySyncService._internal();

  factory HistorySyncService() => _instance;

  @visibleForTesting
  HistorySyncService.forTesting(Directory applicationSupportDirectory)
      : _applicationSupportDirectoryProvider =
            (() async => applicationSupportDirectory);

  final Future<Directory> Function() _applicationSupportDirectoryProvider;
  final AsyncSerialQueue _localLogQueue = AsyncSerialQueue();
  final AsyncSerialQueue _sequenceQueue = AsyncSerialQueue();
  int _captureSequence = 0;

  Future<String> getDeviceId() async {
    return _sequenceQueue.run(() async {
      final existing = GStorage.getSetting(SettingsKeys.historySyncDeviceId);
      if (existing.isNotEmpty) {
        return existing;
      }
      final deviceId = HistorySyncDevice.generateDeviceId();
      await GStorage.putSetting(SettingsKeys.historySyncDeviceId, deviceId);
      return deviceId;
    });
  }

  Future<void> appendUpsertProgress({
    required History history,
    required int episode,
    required int road,
    required int progressMs,
    int? updatedAt,
  }) async {
    final deviceId = await getDeviceId();
    final effectiveUpdatedAt =
        updatedAt ?? history.lastWatchTime.millisecondsSinceEpoch;
    final progressSeq = await _nextSeq();
    final watchStateSeq = await _nextSeq();
    final events = [
      HistorySyncEvent.upsertProgress(
        deviceId: deviceId,
        seq: progressSeq,
        history: history,
        episode: episode,
        road: road,
        progressMs: progressMs,
        updatedAt: effectiveUpdatedAt,
      ),
      HistorySyncEvent.upsertWatchState(
        deviceId: deviceId,
        seq: watchStateSeq,
        history: history,
        episode: episode,
        updatedAt: effectiveUpdatedAt,
      ),
    ];
    await appendEvents(events);
  }

  Future<void> appendEvent(HistorySyncEvent event) async {
    await appendEvents([event]);
  }

  Future<void> appendEvents(Iterable<HistorySyncEvent> events) async {
    final content = HistorySyncCodec.eventsToJsonLines(events);
    if (content.isEmpty) {
      return;
    }
    await _localLogQueue.run(() async {
      final file = await localChangeLogFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(
        content,
        mode: FileMode.append,
        flush: true,
      );
    });
  }

  Future<void> appendDeleteHistory(History history) => _appendDeletion(history);

  Future<void> appendClearAll() => _appendDeletion(null);

  Future<void> _appendDeletion(History? history) async {
    final enabled = _historySyncEnabled;
    // Never-synced devices have no remote records to invalidate. Keep a
    // best-effort tombstone for devices that temporarily disabled sync.
    if (!enabled &&
        GStorage.getSetting(SettingsKeys.historySyncDeviceId).isEmpty) {
      return;
    }
    try {
      final deviceId = await getDeviceId();
      final seq = await _nextSeq();
      final now = DateTime.now().millisecondsSinceEpoch;
      await appendEvent(
        history == null
            ? HistorySyncEvent.clearAll(
                deviceId: deviceId,
                seq: seq,
                updatedAt: now,
              )
            : HistorySyncEvent.deleteHistory(
                deviceId: deviceId,
                seq: seq,
                updatedAt: now,
                entityKey: history.key,
              ),
      );
    } catch (error, stackTrace) {
      if (enabled) rethrow;
      KazumiLogger().w(
        'HistorySync: unable to record offline deletion',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<List<HistorySyncEvent>> buildLocalStateEvents() {
    return HistoryStorageCoordinator().run(() async {
      // Startup tolerates a failed backup. Do not let reconciliation replace
      // v1 rows unless the backup and migration have since succeeded.
      await GStorage.migrateHistoryBox(GStorage.histories);
      return buildStateEventsFromHistories(GStorage.histories.values);
    });
  }

  static List<HistorySyncEvent> buildStateEventsFromHistories(
    Iterable<History> histories,
  ) {
    return histories
        .expand((history) => HistorySyncEvent.fromHistory(history))
        .toList();
  }

  Future<HistorySyncSnapshot> reconcileAndApplySnapshot(
    HistorySyncSnapshot snapshot,
  ) {
    return HistoryStorageCoordinator().run(() async {
      final active = await localChangeLogFile();
      final reconciled = await mergeEventFiles(
        snapshot: snapshot,
        eventFiles: [if (await active.exists()) active],
        tolerateMalformedLines: true,
        inMemoryEvents: buildStateEventsFromHistories(
          GStorage.histories.values,
        ),
      );
      await _applySnapshotToLocal(reconciled);
      return reconciled;
    });
  }

  Future<void> _applySnapshotToLocal(HistorySyncSnapshot snapshot) async {
    final historiesByKey = {
      for (final history in snapshot.histories) history.key: history,
    };
    final staleKeys = GStorage.histories.keys
        .where((key) => !historiesByKey.containsKey(key))
        .toList();

    if (historiesByKey.isNotEmpty) {
      await GStorage.histories.putAll(historiesByKey);
    }
    if (staleKeys.isNotEmpty) {
      await GStorage.discardHistoryBackup(GStorage.histories);
      await GStorage.histories.deleteAll(staleKeys);
    }
    await GStorage.histories.flush();
  }

  /// Rotate active logs for concurrent appends; retain pending files until sync commits.
  Future<HistorySyncLogBatch> prepareLocalLogs({
    required Directory runDirectory,
    required bool forceCheckpoint,
  }) {
    return _localLogQueue.run(() async {
      final activeFile = await localChangeLogFile();
      await activeFile.parent.create(recursive: true);
      await runDirectory.create(recursive: true);

      final pendingFiles = await _pendingLocalLogFiles(activeFile.parent);
      final activeLength =
          await activeFile.exists() ? await activeFile.length() : 0;
      final pendingLength = await _totalFileLength(pendingFiles);
      final shouldCheckpoint = forceCheckpoint ||
          pendingFiles.isNotEmpty ||
          activeLength + pendingLength > checkpointLogThresholdBytes;

      if (shouldCheckpoint) {
        if (activeLength > 0) {
          final separator = Platform.pathSeparator;
          final pendingFile = File(
            '${activeFile.parent.path}$separator'
            '$_pendingLogPrefix'
            '${DateTime.now().microsecondsSinceEpoch}.'
            '${_captureSequence++}.jsonl',
          );
          await activeFile.rename(pendingFile.path);
          pendingFiles.add(pendingFile);
        }
        pendingFiles.sort((a, b) => a.path.compareTo(b.path));
        return HistorySyncLogBatch(
          files: pendingFiles,
          shouldCheckpoint: true,
        );
      }

      if (activeLength == 0) {
        return HistorySyncLogBatch(
          files: [],
          shouldCheckpoint: false,
        );
      }

      final stableCopy = File(
        '${runDirectory.path}${Platform.pathSeparator}local-events.jsonl',
      );
      await activeFile.copy(stableCopy.path);
      return HistorySyncLogBatch(
        files: [stableCopy],
        shouldCheckpoint: false,
      );
    });
  }

  /// Sanitize the upload and active log so corrupt lines do not keep propagating.
  Future<File?> copyActiveLogForUpload(Directory runDirectory) {
    return _localLogQueue.run(() async {
      final activeFile = await localChangeLogFile();
      if (!await activeFile.exists() || await activeFile.length() == 0) {
        return null;
      }
      final uploadFile = File(
        '${runDirectory.path}${Platform.pathSeparator}'
        'local-events-upload.jsonl',
      );
      final result = await _sanitizeEventLogCopy(
        sourcePath: activeFile.path,
        targetPath: uploadFile.path,
      );
      final malformedLines = result['malformedLines']!;
      if (malformedLines > 0) {
        KazumiLogger().w(
          'HistorySync: dropped $malformedLines malformed line(s) '
          'from local event log upload',
        );
        await _repairActiveLog(activeFile, uploadFile);
      }
      if (result['validLines'] == 0) {
        return null;
      }
      return uploadFile;
    });
  }

  /// Requires [_localLogQueue] to prevent appends during replacement.
  Future<void> _repairActiveLog(File activeFile, File sanitizedFile) async {
    try {
      final tempFile = File('${activeFile.path}.repair');
      await sanitizedFile.copy(tempFile.path);
      await tempFile.rename(activeFile.path);
      KazumiLogger().w(
        'HistorySync: rewrote local event log without malformed lines',
      );
    } catch (e, stackTrace) {
      KazumiLogger().w(
        'HistorySync: failed to repair local event log',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> completeCheckpoint(HistorySyncLogBatch batch) {
    return _localLogQueue.run(() async {
      if (!batch.shouldCheckpoint) {
        return;
      }
      for (final file in batch.files) {
        if (_isPendingLocalLog(file) && await file.exists()) {
          await file.delete();
        }
      }
    });
  }

  Future<HistorySyncSnapshot> readSnapshotFile(File file) async {
    final path = file.path;
    final json = await Isolate.run(() => _readSnapshotFile(path));
    final schema = json['schemaVersion'];
    if (schema is! int) {
      throw const FormatException('Missing history snapshot version');
    }
    if (schema != 1 && schema != 2) {
      throw UnsupportedError('Unsupported history snapshot version: $schema');
    }
    if (json['histories'] is! List) {
      throw const FormatException('Missing histories in snapshot');
    }
    final snapshot = HistorySyncSnapshot.fromJson(json);
    // A v1 snapshot is merged with its logs before being imported. Validate
    // the clocks now so a broken snapshot cannot poison otherwise valid logs.
    for (final version in [
      ...snapshot.itemVersions.values,
      ...snapshot.progressVersions.values.expand((row) => row.values),
      ...snapshot.deletedVersions.values,
      if (snapshot.clearVersion != null) snapshot.clearVersion!,
    ]) {
      HistorySyncVersion.parse(version);
    }
    return snapshot;
  }

  /// Optionally skip malformed lines while logging each failure.
  Future<HistorySyncSnapshot> mergeEventFiles({
    required HistorySyncSnapshot snapshot,
    required Iterable<File> eventFiles,
    required Iterable<HistorySyncEvent> inMemoryEvents,
    bool tolerateMalformedLines = false,
  }) async {
    final request = <String, dynamic>{
      'snapshot': snapshot.toJson(),
      'eventFiles': eventFiles.map((file) => file.path).toList(),
      'events': inMemoryEvents.map((event) => event.toJson()).toList(),
      'tolerateMalformedLines': tolerateMalformedLines,
    };
    final response = await Isolate.run(() => _mergeHistoryEventFiles(request));
    final skippedLines = Map<String, int>.from(response['skippedLines'] as Map);
    for (final entry in skippedLines.entries) {
      KazumiLogger().w(
        'HistorySync: skipped ${entry.value} malformed line(s) '
        'in local event log ${entry.key}',
      );
    }
    return HistorySyncSnapshot.fromJson(
      Map<String, dynamic>.from(response['snapshot'] as Map),
    );
  }

  /// Merge each remote file atomically so one invalid log cannot block other devices.
  Future<HistorySyncSnapshot> mergeRemoteEventFiles({
    required HistorySyncSnapshot snapshot,
    required Iterable<File> eventFiles,
    required Future<void> Function(
      File file,
      Object error,
      StackTrace stackTrace,
    ) onInvalidFile,
  }) async {
    var mergedSnapshot = snapshot;
    for (final file in eventFiles) {
      try {
        mergedSnapshot = await mergeEventFiles(
          snapshot: mergedSnapshot,
          eventFiles: [file],
          inMemoryEvents: const [],
        );
      } on FileSystemException {
        rethrow;
      } catch (e, stackTrace) {
        await onInvalidFile(file, e, stackTrace);
      }
    }
    return mergedSnapshot;
  }

  Future<void> writeSnapshotFile(
    HistorySyncSnapshot snapshot,
    File file,
  ) async {
    final path = file.path;
    final snapshotJson = snapshot.toJson();
    await Isolate.run(() async {
      final target = File(path);
      await target.parent.create(recursive: true);
      await target.writeAsString(
        jsonEncode(snapshotJson),
        flush: true,
      );
    });
  }

  Future<File> localChangeLogFile() async {
    final directory = await _applicationSupportDirectoryProvider();
    return File('${directory.path}/webdavTemp/history-v2/history.local.jsonl');
  }

  Future<int> _nextSeq() async {
    return _sequenceQueue.run(() async {
      final value = GStorage.getSetting(SettingsKeys.historySyncSequence);
      final next = value + 1;
      await GStorage.putSetting(SettingsKeys.historySyncSequence, next);
      return next;
    });
  }

  Future<List<File>> _legacyLogFiles() async {
    final root = await _applicationSupportDirectoryProvider();
    final directory = Directory('${root.path}/webdavTemp');
    final active = File('${directory.path}/history.local.jsonl');
    return [
      ...await _pendingLocalLogFiles(directory),
      if (await active.exists()) active,
    ];
  }

  File _legacyLogMarker(File file) => File('${file.path}.imported');

  Future<bool> _matchesImport(File marker, Digest digest) async {
    if (!await marker.exists()) return false;
    final bytes = await marker.readAsBytes();
    final size = digest.bytes.length;
    return bytes.length == 2 * size &&
        listEquals(bytes.sublist(size), digest.bytes);
  }

  Future<List<LegacyHistoryLog>> legacyLogsForImport(
    Directory runDirectory,
  ) async {
    final logs = <LegacyHistoryLog>[];
    for (final file in await _legacyLogFiles()) {
      // Hash the exact bytes that will be merged, even if the source is replaced.
      final snapshot = await file.copy(
        '${runDirectory.path}/legacy-${logs.length}.jsonl',
      );
      final digest = await calculateFileDigest(snapshot);
      final marker = _legacyLogMarker(file);
      if (await _matchesImport(marker, digest)) continue;
      logs.add((snapshot: snapshot, marker: marker, digest: digest));
    }
    return logs;
  }

  // Bind each input to the exact checkpoint before MOVE. A pending file alone
  // never authorizes cleanup or suppresses a retry.
  Future<void> stageLegacyImport(
    List<LegacyHistoryLog> logs,
    File checkpoint,
  ) async {
    if (logs.isEmpty) return;
    final published = await calculateFileDigest(checkpoint);
    for (final log in logs) {
      final temp = File('${log.snapshot.path}.pending');
      await temp.writeAsBytes([
        ...published.bytes,
        ...log.digest.bytes,
      ], flush: true);
      await temp.rename('${log.marker.path}.pending');
    }
  }

  Future<void> confirmLegacyImport(
    File checkpoint, {
    bool replacing = false,
  }) async {
    Digest? published;
    for (final file in await _legacyLogFiles()) {
      final marker = _legacyLogMarker(file);
      final pending = File('${marker.path}.pending');
      try {
        if (!await pending.exists()) continue;
        final bytes = await pending.readAsBytes();
        published ??= await calculateFileDigest(checkpoint);
        final size = published.bytes.length;
        if (bytes.length == 2 * size &&
            listEquals(bytes.sublist(0, size), published.bytes)) {
          await pending.rename(marker.path);
        }
      } on FileSystemException catch (e) {
        if (replacing) rethrow;
        KazumiLogger().w('HistorySync: will retry v1 confirmation', error: e);
      }
    }
  }

  Future<void> retireLegacyLogs() async {
    try {
      for (final file in await _legacyLogFiles()) {
        try {
          final marker = _legacyLogMarker(file);
          if (!await marker.exists()) continue;
          if (!await _matchesImport(marker, await calculateFileDigest(file))) {
            continue;
          }
          await file.delete();
          await marker.delete();
        } on FileSystemException catch (e) {
          KazumiLogger().w('HistorySync: will retry v1 log cleanup', error: e);
        }
      }
    } on FileSystemException catch (e) {
      KazumiLogger().w('HistorySync: cannot list v1 logs for cleanup', error: e);
    }
  }

  bool get _historySyncEnabled =>
      GStorage.getSetting(SettingsKeys.webDavEnable) &&
      GStorage.getSetting(SettingsKeys.webDavEnableHistory);

  Future<void> appendSafely(Future<void> Function() append) async {
    if (!_historySyncEnabled) return;
    try {
      await append();
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'HistorySync: failed to append local change',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  Future<List<File>> _pendingLocalLogFiles(Directory directory) async {
    if (!await directory.exists()) {
      return [];
    }
    final files = <File>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File && _isPendingLocalLog(entity)) {
        files.add(entity);
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  bool _isPendingLocalLog(File file) {
    final name = file.path.split(Platform.pathSeparator).last;
    return name.startsWith(_pendingLogPrefix) && name.endsWith('.jsonl');
  }

  Future<int> _totalFileLength(Iterable<File> files) async {
    var total = 0;
    for (final file in files) {
      if (await file.exists()) {
        total += await file.length();
      }
    }
    return total;
  }
}

class HistorySyncLogBatch {
  HistorySyncLogBatch({
    required List<File> files,
    required this.shouldCheckpoint,
  }) : files = List.unmodifiable(files);

  final List<File> files;
  final bool shouldCheckpoint;
}

Future<Map<String, dynamic>> _readSnapshotFile(String path) async {
  final content = await File(path).openRead().transform(utf8.decoder).join();
  return Map<String, dynamic>.from(jsonDecode(content) as Map);
}

Future<Map<String, dynamic>> _mergeHistoryEventFiles(
  Map<String, dynamic> request,
) async {
  final snapshot = HistorySyncSnapshot.fromJson(
    Map<String, dynamic>.from(request['snapshot'] as Map),
  );
  final merger = HistorySyncStreamMerger(snapshot);
  final eventFiles = (request['eventFiles'] as List).cast<String>();
  final tolerateMalformedLines =
      request['tolerateMalformedLines'] as bool? ?? false;
  final skippedLines = <String, int>{};

  for (final path in eventFiles) {
    final lines = File(path)
        .openRead()
        .transform(Utf8Decoder(allowMalformed: tolerateMalformedLines))
        .transform(const LineSplitter());
    await for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      try {
        merger.add(
          HistorySyncEvent.fromJson(
            Map<String, dynamic>.from(jsonDecode(line) as Map),
          ),
        );
      } catch (_) {
        if (!tolerateMalformedLines) {
          rethrow;
        }
        skippedLines[path] = (skippedLines[path] ?? 0) + 1;
      }
    }
  }

  merger.addAll(
    (request['events'] as List).map(
      (eventJson) => HistorySyncEvent.fromJson(
        Map<String, dynamic>.from(eventJson as Map),
      ),
    ),
  );

  return <String, dynamic>{
    'snapshot': merger.snapshot().toJson(),
    'skippedLines': skippedLines,
  };
}

// Keep the isolate entry point top-level to avoid capturing the service.
Future<Map<String, int>> _sanitizeEventLogCopy({
  required String sourcePath,
  required String targetPath,
}) {
  final request = <String, String>{
    'sourcePath': sourcePath,
    'targetPath': targetPath,
  };
  return Isolate.run(() => _copyValidEventLines(request));
}

// Drop corrupt lines before other devices can quarantine the entire log.
Future<Map<String, int>> _copyValidEventLines(
  Map<String, String> request,
) async {
  final sourcePath = request['sourcePath']!;
  final targetPath = request['targetPath']!;
  final probe = HistorySyncStreamMerger(HistorySyncSnapshot.empty());
  final sink = File(targetPath).openWrite();
  var validLines = 0;
  var malformedLines = 0;
  try {
    final lines = File(sourcePath)
        .openRead()
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter());
    await for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      try {
        probe.add(
          HistorySyncEvent.fromJson(
            Map<String, dynamic>.from(jsonDecode(line) as Map),
          ),
        );
      } catch (_) {
        malformedLines++;
        continue;
      }
      sink.writeln(line);
      validLines++;
    }
  } finally {
    await sink.close();
  }
  return {'validLines': validLines, 'malformedLines': malformedLines};
}
