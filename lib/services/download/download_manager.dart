import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/request/clients/download_http_client.dart';
import 'package:kazumi/request/core/network_error_mapper.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/utils/crypto.dart' show calculateFileHash;
import 'package:kazumi/utils/m3u8_parser.dart';
import 'package:kazumi/utils/m3u8_ad_filter.dart';
import 'package:kazumi/utils/format.dart' as fmt;
import 'package:kazumi/utils/file_system.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/download/download_directory_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path/path.dart' as path;

class _NotM3u8Exception implements Exception {
  final String message;
  _NotM3u8Exception(this.message);
  @override
  String toString() => message;
}

class _InsufficientStorageException implements Exception {
  final int availableBytes;
  final int requiredBytes;
  _InsufficientStorageException(this.availableBytes, this.requiredBytes);
  @override
  String toString() => '存储空间不足';
}

class DownloadTask {
  final String recordKey;
  final int episodeId;
  CancelToken cancelToken;
  bool isPaused;

  DownloadTask({
    required this.recordKey,
    required this.episodeId,
    CancelToken? cancelToken,
    this.isPaused = false,
  }) : cancelToken = cancelToken ?? CancelToken();
}

typedef ProgressCallback = void Function(
      String recordKey,
      int episodeId,
      DownloadEpisode episode,
      double speed,
    );

final _m3u8SegmentFileNamePattern = RegExp(r'^(seg|audio)_\d+\.(ts|m4s)$');
final _byteRangePattern =
    RegExp(r'^bytes (\d+)-(\d+)/(\d+)$', caseSensitive: false);
final _strongETagPattern = RegExp(r'^"[\x21\x23-\x7e\x80-\xff]*"$');

/// Records the strong validator for the bytes written from offset zero.
/// Hash the URL so expiring signed URLs are not stored alongside the video.
class _DirectFileValidator {
  final File file;
  final String resource;

  _DirectFileValidator(String tmpPath, String url)
      : file = File('$tmpPath.etag'),
        resource = sha256.convert(utf8.encode(url)).toString();

  Future<String?> read() async {
    final lines = await file.readAsLines(encoding: latin1);
    if (lines.length == 2 &&
        lines.first == resource &&
        _strongETagPattern.hasMatch(lines.last)) {
      return lines.last;
    }
    return null;
  }

  Future<void> save(String tag) async {
    await file.writeAsString('$resource\n$tag', encoding: latin1, flush: true);
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

({int end, int total}) _readPartialRange(Headers headers, int offset) {
  final match = _byteRangePattern
      .firstMatch(headers.value(HttpHeaders.contentRangeHeader) ?? '');
  final start = int.tryParse(match?.group(1) ?? '');
  final end = int.tryParse(match?.group(2) ?? '');
  final total = int.tryParse(match?.group(3) ?? '');
  if (start != offset ||
      end == null ||
      end < offset ||
      total == null ||
      end >= total) {
    throw const HttpException('服务器返回的视频字节范围不一致，无法继续下载');
  }
  return (end: end, total: total);
}

Future<int> calculateM3u8VideoBytes(String episodeDir) async {
  final dir = Directory(episodeDir);
  if (!await dir.exists()) return 0;

  var totalBytes = 0;
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.isNotEmpty
        ? Uri.decodeComponent(entity.uri.pathSegments.last)
        : entity.path.split(Platform.pathSeparator).last;
    if (!_m3u8SegmentFileNamePattern.hasMatch(name)) continue;

    try {
      totalBytes += await entity.length();
    } on FileSystemException {
      // Ignore transient filesystem failures while reporting display size.
    }
  }
  return totalBytes;
}

class DownloadRequest {
  final String recordKey;
  final int bangumiId;
  final String pluginName;
  final int episodeId;
  final String m3u8Url;
  final Map<String, String> httpHeaders;
  final bool adBlockerEnabled;
  final DownloadEpisode episode;

  const DownloadRequest({
    required this.recordKey,
    required this.bangumiId,
    required this.pluginName,
    required this.episodeId,
    required this.m3u8Url,
    required this.httpHeaders,
    required this.adBlockerEnabled,
    required this.episode,
  });
}

abstract class IDownloadManager {
  ProgressCallback? onProgress;

  bool isDownloading(String recordKey, int episodeId);
  Future<void> enqueue(DownloadRequest request);
  Future<void> enqueuePriority(DownloadRequest request);
  void pause(String recordKey, int episodeId);
  Future<void> resume(DownloadRequest request);
  void cancel(String recordKey, int episodeId);
  String? getLocalVideoPath(DownloadEpisode? episode);
  Future<void> deleteEpisodeFiles(
    DownloadRecord record,
    DownloadEpisode episode,
  );
  Future<void> deleteRecordFiles(DownloadRecord record);
  double getSpeed(String recordKey, int episodeId);
}

class _SpeedTracker {
  int _lastBytes = 0;
  DateTime _lastTime = DateTime.now();
  double currentSpeed = 0.0; // bytes/sec

  void update(int totalBytes) {
    final now = DateTime.now();
    final elapsed = now.difference(_lastTime).inMilliseconds;
    if (elapsed > 500) {
      final bytesDownloaded = totalBytes - _lastBytes;
      currentSpeed = bytesDownloaded / (elapsed / 1000);
      _lastBytes = totalBytes;
      _lastTime = now;
    }
  }

  void reset() {
    _lastBytes = 0;
    _lastTime = DateTime.now();
    currentSpeed = 0.0;
  }
}

class DownloadManager implements IDownloadManager {
  DownloadManager() {
    _loadSettings();
  }

  final DownloadHttpClient _http = DownloadHttpClient.instance;
  final DownloadDirectoryService _directoryService = DownloadDirectoryService();

  final Map<String, DownloadTask> _activeTasks = {};

  /// Last worker of each episode, which may still be unwinding after a pause.
  final Map<String, Completer<void>> _workers = {};
  final List<DownloadRequest> _queue = [];
  final Map<String, _SpeedTracker> _speedTrackers = {};
  int maxParallelEpisodes = 2;
  int maxParallelSegments = 3;
  int _runningCount = 0;

  @override
  ProgressCallback? onProgress;

  static const _minRequiredSpace = 100 * 1024 * 1024; // 100MB minimum
  static const _storageChannel = MethodChannel('com.predidit.kazumi/storage');

  void _loadSettings() {
    maxParallelEpisodes =
        GStorage.getSetting(SettingsKeys.downloadParallelEpisodes);
    maxParallelSegments =
        GStorage.getSetting(SettingsKeys.downloadParallelSegments);
  }

  /// Returns available bytes, or -1 if unable to determine
  Future<int> _getAvailableStorage(String path) async {
    try {
      final result = await _storageChannel.invokeMethod<int>(
        'getAvailableStorage',
        {'path': path},
      );
      return result ?? -1;
    } on MissingPluginException {
      return -1;
    } catch (e) {
      KazumiLogger().w('DownloadManager: failed to get storage info', error: e);
      return -1;
    }
  }

  Future<void> _checkStorageSpace(String downloadDir,
      {int requiredBytes = 0}) async {
    final available = await _getAvailableStorage(downloadDir);
    if (available == -1) return; // Skip check if unable to determine

    final required = requiredBytes > 0 ? requiredBytes : _minRequiredSpace;
    if (available < required) {
      throw _InsufficientStorageException(available, required);
    }
  }

  String _getStorageErrorMessage(FileSystemException e) {
    // POSIX error code 28 = ENOSPC (No space left on device)
    if (e.osError?.errorCode == 28) {
      return '存储空间不足，请清理后重试';
    }
    // POSIX error code 13 = EACCES (Permission denied)
    if (e.osError?.errorCode == 13) {
      return '存储权限被拒绝';
    }
    // POSIX error code 30 = EROFS (Read-only file system)
    if (e.osError?.errorCode == 30) {
      return '存储为只读，无法写入';
    }
    return '存储错误: ${e.message}';
  }

  @override
  double getSpeed(String recordKey, int episodeId) {
    final key = _taskKey(recordKey, episodeId);
    return _speedTrackers[key]?.currentSpeed ?? 0.0;
  }

  String _taskKey(String recordKey, int episodeId) => '${recordKey}_$episodeId';

  @override
  bool isDownloading(String recordKey, int episodeId) =>
      _activeTasks.containsKey(_taskKey(recordKey, episodeId));

  /// Resolves the episode directory (kept from a previous attempt if any),
  /// verifies it is writable, and persists it on the episode.
  Future<String> _prepareEpisodeDir(
    DownloadEpisode episode,
    int bangumiId,
    String pluginName,
    String recordKey,
  ) async {
    final storedDir = episode.downloadDirectory.trim();
    final episodeDir = storedDir.isNotEmpty
        ? storedDir
        : path.join(
            await _directoryService.getDownloadDirectory(),
            episode.relativeDirectory(recordKey, bangumiId, pluginName),
          );
    await ensureDirectoryWritable(episodeDir);
    episode.downloadDirectory = episodeDir;
    await _checkStorageSpace(episodeDir);
    return episodeDir;
  }

  /// The previous worker has stopped. Publish the new identity only after
  /// cleanup succeeds, so an interrupted retry cannot mix two sources.
  Future<void> _bindPartialFiles(
    String directory,
    String identity, {
    bool allowLegacyPrefix = false,
    bool preservePartialFiles = false,
  }) async {
    final marker = File(path.join(directory, '.media-source'));
    final saved = await marker.exists() ? await marker.readAsString() : null;
    if (saved == identity) return;
    final auxiliary = RegExp(r'^(init_\d+\.mp4|key_\d+\.key)$');
    await for (final file in Directory(directory).list(followLinks: false)) {
      if (file is! File) continue;
      final name = path.basename(file.path);
      final direct = name == 'video.mp4.tmp' || name == 'video.mp4.tmp.etag';
      if (_m3u8SegmentFileNamePattern.hasMatch(name) ||
          auxiliary.hasMatch(name) ||
          (direct && (saved != null || !allowLegacyPrefix))) {
        if (preservePartialFiles) {
          throw const FormatException('无法续传，重试无效可删除该集重下');
        }
        await file.delete();
      }
    }
    await marker.writeAsString(identity, flush: true);
  }

  Future<String?> _episodeDirForDeletion(
    DownloadRecord record,
    DownloadEpisode episode,
  ) async {
    cancel(record.key, episode.id);
    // The cancelled worker may still hold files open or assign its directory.
    await _workers[_taskKey(record.key, episode.id)]?.future;
    final storedDir = episode.downloadDirectory.trim();
    if (storedDir.isNotEmpty) return storedDir;
    // After an abrupt exit Hive may not yet have the worker's directory.
    final unknown = record.sourceId != null &&
        episode.status != DownloadStatus.completed &&
        episode.localM3u8Path.isEmpty &&
        episode.totalBytes == 0 &&
        episode.downloadedSegments == 0;
    final String base;
    try {
      base = record.sourceId == null
          ? await getDefaultDownloadDirectory()
          : await _directoryService.getDownloadDirectory();
    } on DownloadDirectoryException {
      // Queued episodes are paused on restart and before deletion.
      if (unknown &&
          (episode.status == DownloadStatus.failed ||
              episode.status == DownloadStatus.paused) &&
          episode.totalSegments == 0 &&
          episode.progressPercent == 0 &&
          episode.completedAt == null) {
        return null;
      }
      rethrow;
    }
    final directory = path.join(
      base,
      episode.relativeDirectory(
        record.key,
        record.bangumiId,
        record.pluginName,
      ),
    );
    // Never delete an unrelated directory under a newly selected root.
    if (unknown && !await File(path.join(directory, '.media-source')).exists()) {
      return null;
    }
    return directory;
  }

  @override
  Future<void> enqueue(DownloadRequest request) async {
    final key = _taskKey(request.recordKey, request.episodeId);
    if (_activeTasks[key]?.isPaused == false) return;

    final task = DownloadTask(
      recordKey: request.recordKey,
      episodeId: request.episodeId,
    );

    if (_runningCount < maxParallelEpisodes) {
      _runningCount++;
      _activeTasks[key] = task;
      _runEpisodeDownload(
        task: task,
        bangumiId: request.bangumiId,
        pluginName: request.pluginName,
        m3u8Url: request.m3u8Url,
        httpHeaders: request.httpHeaders,
        adBlockerEnabled: request.adBlockerEnabled,
        episode: request.episode,
      );
    } else {
      request.episode.status = DownloadStatus.pending;
      _queue.add(request);
      _activeTasks[key] = task;
    }
  }

  @override
  Future<void> enqueuePriority(DownloadRequest request) async {
    final key = _taskKey(request.recordKey, request.episodeId);
    pause(request.recordKey, request.episodeId);

    final task = DownloadTask(
      recordKey: request.recordKey,
      episodeId: request.episodeId,
    );

    // Start immediately, bypassing the parallel limit (priority download)
    _runningCount++;
    _activeTasks[key] = task;
    _runEpisodeDownload(
      task: task,
      bangumiId: request.bangumiId,
      pluginName: request.pluginName,
      m3u8Url: request.m3u8Url,
      httpHeaders: request.httpHeaders,
      adBlockerEnabled: request.adBlockerEnabled,
      episode: request.episode,
    );
  }

  @override
  void pause(String recordKey, int episodeId) {
    final key = _taskKey(recordKey, episodeId);
    final task = _activeTasks[key];
    if (task != null) {
      task.isPaused = true;
      task.cancelToken.cancel('paused');
      final queued = _queue.length;
      _queue.removeWhere(
        (r) => r.recordKey == recordKey && r.episodeId == episodeId,
      );
      // A queued task has no worker to release its key.
      if (_queue.length != queued) _activeTasks.remove(key);
    }
  }

  @override
  Future<void> resume(DownloadRequest request) async {
    final key = _taskKey(request.recordKey, request.episodeId);
    _activeTasks.remove(key);

    final task = DownloadTask(
      recordKey: request.recordKey,
      episodeId: request.episodeId,
    );
    _activeTasks[key] = task;

    if (_runningCount < maxParallelEpisodes) {
      _runningCount++;
      _runEpisodeDownload(
        task: task,
        bangumiId: request.bangumiId,
        pluginName: request.pluginName,
        m3u8Url: request.m3u8Url,
        httpHeaders: request.httpHeaders,
        adBlockerEnabled: request.adBlockerEnabled,
        episode: request.episode,
      );
    } else {
      _queue.add(request);
    }
  }

  @override
  void cancel(String recordKey, int episodeId) {
    final key = _taskKey(recordKey, episodeId);
    final task = _activeTasks[key];
    if (task != null) {
      // The unwinding worker then leaves its episode paused, never active.
      task.isPaused = true;
      task.cancelToken.cancel('cancelled');
      _activeTasks.remove(key);
      _queue.removeWhere(
        (r) => r.recordKey == recordKey && r.episodeId == episodeId,
      );
    }
  }

  void _processQueue() {
    while (_runningCount < maxParallelEpisodes && _queue.isNotEmpty) {
      final request = _queue.removeAt(0);
      final key = _taskKey(request.recordKey, request.episodeId);
      final existingTask = _activeTasks[key];
      if (existingTask == null ||
          existingTask.isPaused ||
          existingTask.cancelToken.isCancelled) {
        _activeTasks.remove(key);
        continue;
      }

      _runningCount++;
      _runEpisodeDownload(
        task: existingTask,
        bangumiId: request.bangumiId,
        pluginName: request.pluginName,
        m3u8Url: request.m3u8Url,
        httpHeaders: request.httpHeaders,
        adBlockerEnabled: request.adBlockerEnabled,
        episode: request.episode,
      );
    }
  }

  Future<void> _runEpisodeDownload({
    required DownloadTask task,
    required int bangumiId,
    required String pluginName,
    required String m3u8Url,
    required Map<String, String> httpHeaders,
    required bool adBlockerEnabled,
    required DownloadEpisode episode,
  }) async {
    final key = _taskKey(task.recordKey, task.episodeId);
    final previous = _workers[key];
    final worker = _workers[key] = Completer<void>();
    try {
      await previous?.future;
      if (task.cancelToken.isCancelled) {
        episode.status = DownloadStatus.paused;
        _notifyProgress(task, episode);
        return;
      }

      final episodeDir = await _prepareEpisodeDir(
        episode,
        bangumiId,
        pluginName,
        task.recordKey,
      );

      episode.status = DownloadStatus.downloading;
      _notifyProgress(task, episode);

      String m3u8Content;
      try {
        m3u8Content = await _fetchM3u8(m3u8Url, httpHeaders, task.cancelToken);
      } on _NotM3u8Exception {
        KazumiLogger().i(
          'DownloadManager: URL is not M3U8, falling back to direct file download '
          'for episode ${task.episodeId}',
        );
        await _runDirectFileDownload(
          task: task,
          bangumiId: bangumiId,
          pluginName: pluginName,
          videoUrl: m3u8Url,
          httpHeaders: httpHeaders,
          episode: episode,
        );
        return;
      }

      final type = M3u8Parser.detectType(m3u8Content);
      String mediaM3u8Content = m3u8Content;
      String mediaM3u8Url = m3u8Url;
      M3u8Variant? variant;
      String? audioM3u8Url;

      if (type == M3u8Type.master) {
        final master = M3u8Parser.parseMasterPlaylist(m3u8Content, m3u8Url);
        variant = master.bestVariant;
        audioM3u8Url = master.audioUris[variant.audioGroup];
        mediaM3u8Url = variant.uri;
        mediaM3u8Content =
            await _fetchM3u8(mediaM3u8Url, httpHeaders, task.cancelToken);
      }

      // A missing child can shift discontinuity groups between renditions.
      final resolvedPlaylist = await _resolveMediaPlaylist(
          mediaM3u8Content, mediaM3u8Url, httpHeaders, task.cancelToken,
          strict: !adBlockerEnabled || audioM3u8Url != null);
      var audioSegments = <M3u8Segment>[];
      if (audioM3u8Url != null) {
        final audioPlaylist = await _resolveMediaPlaylist(
            await _fetchM3u8(audioM3u8Url, httpHeaders, task.cancelToken),
            audioM3u8Url,
            httpHeaders,
            task.cancelToken,
            strict: true);
        audioSegments = audioPlaylist.segments;
      }

      if (!resolvedPlaylist.isVod) {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = '不支持下载直播流 (无有效分片)';
        _notifyProgress(task, episode);
        return;
      }

      if (resolvedPlaylist.segments.isEmpty) {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = 'M3U8 中未找到可下载的分片';
        _notifyProgress(task, episode);
        return;
      }

      List<M3u8Segment> segments = resolvedPlaylist.segments;
      if (adBlockerEnabled) {
        segments = M3u8AdFilter.filterAds(segments);
        // Renditions share discontinuities, so drop the same groups from both.
        final groups = segments.map((s) => s.discontinuityGroup).toSet();
        audioSegments = audioSegments
            .where((s) => groups.contains(s.discontinuityGroup))
            .toList();
      }
      if (audioM3u8Url != null && audioSegments.isEmpty) {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = 'M3U8 中未找到可下载的音频分片';
        _notifyProgress(task, episode);
        return;
      }

      if (task.cancelToken.isCancelled) {
        if (task.isPaused) episode.status = DownloadStatus.paused;
        _notifyProgress(task, episode);
        return;
      }
      final allSegments = [...segments, ...audioSegments];
      // A failed child playlist is harmless only if its group was filtered.
      if (allSegments.any((s) => s.isNestedPlaylist)) {
        throw const FormatException('无法完整加载嵌套 M3U8 播放列表');
      }
      // Stage keys before touching the previous download. A URL can sign
      // the same key again, or serve a different key at the same address.
      final keys = M3u8Parser.extractUniqueKeys(
        M3u8MediaPlaylist(
          segments: allSegments,
          targetDuration: resolvedPlaylist.targetDuration,
          isVod: true,
        ),
      );
      final keyUriToLocal = <String, String>{};
      final keyHashes = <String, String>{};
      for (final (i, key) in keys.indexed) {
        final name = 'key_$i.key';
        final file = File(path.join(episodeDir, '$name.tmp'));
        await _http.download(key.uri, file.path,
            headers: httpHeaders, cancelToken: task.cancelToken);
        if (key.method == 'AES-128' && await file.length() != 16) {
          await file.delete();
          throw const FormatException('无效的 M3U8 AES-128 密钥长度');
        }
        keyHashes[key.uri] = await calculateFileHash(file);
        keyUriToLocal[key.uri] = name;
      }
      if (task.cancelToken.isCancelled) {
        if (task.isPaused) episode.status = DownloadStatus.paused;
        _notifyProgress(task, episode);
        return;
      }

      List<String?>? keyIdentity(M3u8Key? key) => key == null
          ? null
          : [key.method, _playlistResource(key.uri), key.iv, keyHashes[key.uri]];

      // A token change can split a shared map and shift later init file names.
      final mapToLocal = <M3u8Map, String>{};
      for (final segment in allSegments) {
        if (segment.map case final map?) {
          mapToLocal.putIfAbsent(map, () => 'init_${mapToLocal.length}.mp4');
        }
      }

      // Compare the resolved segments, including nested playlists. Only the
      // digest is persisted, since URLs can contain expiring credentials.
      final signature = jsonEncode([
        // A sniffed POST playlist uses a temporary, content-derived filename.
        path.isAbsolute(m3u8Url) ? null : _playlistResource(m3u8Url),
        segments.length,
        for (final s in allSegments)
          [
            _playlistResource(s.uri),
            s.duration,
            s.byteRange?.offset,
            s.byteRange?.length,
            keyIdentity(s.key),
            if (s.map case final map?)
              [_playlistResource(map.uri), mapToLocal[map]],
            s.map?.byteRange?.offset,
            s.map?.byteRange?.length,
            keyIdentity(s.map?.key),
          ],
      ]);
      await _bindPartialFiles(
        episodeDir,
        sha256.convert(utf8.encode(signature)).toString(),
        preservePartialFiles:
            resolvedPlaylist.segments.any((s) => s.isNestedPlaylist),
      );
      for (final name in keyUriToLocal.values) {
        final keyPath = path.join(episodeDir, name);
        await File('$keyPath.tmp').rename(keyPath);
      }

      final files = [
        for (final MapEntry(key: map, value: name) in mapToLocal.entries)
          (uri: map.uri, range: map.byteRange, name: name),
        for (final (prefix, list) in [
          ('seg', segments),
          ('audio', audioSegments),
        ])
          for (final (i, segment) in list.indexed)
            (
              uri: segment.uri,
              range: segment.byteRange,
              name: M3u8Parser.localSegmentName(segment, prefix, i),
            ),
      ];

      episode.totalSegments = files.length;
      episode.downloadedSegments = 0;
      _notifyProgress(task, episode);
      final episodeDirObj = Directory(episodeDir);
      if (await episodeDirObj.exists()) {
        await for (final entity in episodeDirObj.list()) {
          if (entity.path.endsWith('.tmp')) {
            try {
              await entity.delete();
            } catch (_) {}
          }
        }
      }

      final existingSegments = <int>{};
      var existingBytes = 0;
      for (int i = 0; i < files.length; i++) {
        final segFile = File(path.join(episodeDir, files[i].name));
        if (await segFile.exists()) {
          final segmentBytes = await segFile.length();
          if (segmentBytes <= 0) continue;
          final range = files[i].range;
          if (range != null && segmentBytes != range.length) continue;
          existingSegments.add(i);
          episode.downloadedSegments++;
          existingBytes += segmentBytes;
        }
      }
      episode.totalBytes = existingBytes;
      episode.progressPercent = episode.totalSegments > 0
          ? episode.downloadedSegments / episode.totalSegments
          : 0.0;
      _notifyProgress(task, episode);

      final pendingIndices = <int>[];
      for (int i = 0; i < files.length; i++) {
        if (!existingSegments.contains(i)) {
          pendingIndices.add(i);
        }
      }

      var sessionBytes = 0;
      int failedCount = 0;
      final transfers = <Future<void>>[];
      final semaphore = _Semaphore(maxParallelSegments);

      _speedTrackers[key] = _SpeedTracker();

      for (final idx in pendingIndices) {
        if (task.isPaused || task.cancelToken.isCancelled) break;

        await semaphore.acquire();
        if (task.isPaused || task.cancelToken.isCancelled) {
          semaphore.release();
          break;
        }

        transfers.add(_downloadSegmentWithRetry(
          files[idx].uri,
          path.join(episodeDir, files[idx].name),
          httpHeaders,
          task.cancelToken,
          range: files[idx].range,
        ).then((bytes) {
          sessionBytes += bytes;
          episode.downloadedSegments++;
          episode.totalBytes = existingBytes + sessionBytes;
          episode.progressPercent =
              episode.downloadedSegments / episode.totalSegments;
          _speedTrackers[key]?.update(sessionBytes);
          _notifyProgress(task, episode);
        }).catchError((e) {
          failedCount++;
        }).whenComplete(semaphore.release));
      }
      await Future.wait(transfers);

      if (task.isPaused || task.cancelToken.isCancelled) {
        if (task.isPaused) {
          episode.status = DownloadStatus.paused;
        }
        _notifyProgress(task, episode);
        return;
      }

      if (failedCount > 0) {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = '$failedCount 个分片下载失败';
        _notifyProgress(task, episode);
        return;
      }

      final targetDuration = adBlockerEnabled
          ? M3u8AdFilter.calculateTargetDuration(segments)
          : resolvedPlaylist.targetDuration;
      var localM3u8 = M3u8Parser.buildLocalM3u8(
        segments,
        targetDuration: targetDuration,
        keyUriToLocal: keyUriToLocal,
        mapToLocal: mapToLocal,
      );
      if (variant != null && audioSegments.isNotEmpty) {
        final audioM3u8 = M3u8Parser.buildLocalM3u8(
          audioSegments,
          targetDuration: M3u8AdFilter.calculateTargetDuration(audioSegments),
          keyUriToLocal: keyUriToLocal,
          mapToLocal: mapToLocal,
          segmentPrefix: 'audio',
        );
        await File(path.join(episodeDir, 'video.m3u8'))
            .writeAsString(localM3u8);
        await File(path.join(episodeDir, 'audio.m3u8'))
            .writeAsString(audioM3u8);
        localM3u8 = M3u8Parser.buildLocalMasterM3u8(
          variant,
          videoUri: 'video.m3u8',
          audioUri: 'audio.m3u8',
        );
      }
      final m3u8Path = path.join(episodeDir, 'playlist.m3u8');
      await File(m3u8Path).writeAsString(localM3u8);
      final finalVideoBytes = await calculateM3u8VideoBytes(episodeDir);

      episode.status = DownloadStatus.completed;
      episode.localM3u8Path = m3u8Path;
      episode.progressPercent = 1.0;
      episode.completedAt = DateTime.now();
      episode.totalBytes =
          finalVideoBytes > 0 ? finalVideoBytes : existingBytes + sessionBytes;
      _notifyProgress(task, episode);

      KazumiLogger().i(
        'DownloadManager: episode ${task.episodeId} completed. '
        '${files.length} segments, ${(episode.totalBytes / 1024 / 1024).toStringAsFixed(1)} MB',
      );
    } on _InsufficientStorageException catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage =
          '存储空间不足 (可用: ${fmt.formatBytes(e.availableBytes)})';
      _notifyProgress(task, episode);
      KazumiLogger().w('DownloadManager: insufficient storage space', error: e);
    } on FileSystemException catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage = _getStorageErrorMessage(e);
      _notifyProgress(task, episode);
      KazumiLogger().e('DownloadManager: file system error', error: e);
    } on NetworkException catch (e) {
      if (e.type == NetworkExceptionType.cancel) {
        if (task.isPaused) {
          episode.status = DownloadStatus.paused;
        }
      } else {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = e.message;
      }
      _notifyProgress(task, episode);
    } catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage = e is FormatException ? e.message : e.toString();
      _notifyProgress(task, episode);
      KazumiLogger().e('DownloadManager: episode download failed', error: e);
    } finally {
      final owner = _activeTasks[key];
      if (owner != null && !identical(owner, task)) {
        episode.status = DownloadStatus.pending;
      }
      worker.complete();
      if (identical(_workers[key], worker)) _workers.remove(key);
      _onTaskComplete(task);
    }
  }

  Future<void> _runDirectFileDownload({
    required DownloadTask task,
    required int bangumiId,
    required String pluginName,
    required String videoUrl,
    required Map<String, String> httpHeaders,
    required DownloadEpisode episode,
  }) async {
    final key = _taskKey(task.recordKey, task.episodeId);
    try {
      final episodeDir = await _prepareEpisodeDir(
        episode,
        bangumiId,
        pluginName,
        task.recordKey,
      );

      final filePath = path.join(episodeDir, 'video.mp4');
      final tmpPath = '$filePath.tmp';

      final validator = _DirectFileValidator(tmpPath, videoUrl);
      await _bindPartialFiles(
        episodeDir,
        validator.resource,
        // Legacy downloads without a page cannot be re-resolved. Otherwise
        // require a saved validator, checked against the URL below.
        allowLegacyPrefix: (episode.storageId == null &&
                episode.episodePageUrl.isEmpty) ||
            await validator.file.exists(),
      );
      final tmpFile = File(tmpPath);
      var received = await tmpFile.exists() ? await tmpFile.length() : 0;
      String? strongETag;

      Future<void> discardPrefix() async {
        await tmpFile.delete();
        received = 0;
        episode.totalBytes = 0;
        episode.progressPercent = 0;
        strongETag = null;
        await validator.clear();
      }

      if (received > 0 && await validator.file.exists()) {
        strongETag = await validator.read();
        if (strongETag == null) await discardPrefix();
      }

      episode.totalSegments = 1;
      episode.downloadedSegments = 0;
      _notifyProgress(task, episode);

      final requestHeaders = Map<String, String>.from(httpHeaders)
        ..removeWhere((key, _) =>
            key.toLowerCase() == HttpHeaders.rangeHeader ||
            key.toLowerCase() == HttpHeaders.acceptEncodingHeader ||
            key.toLowerCase() == HttpHeaders.ifRangeHeader)
        ..[HttpHeaders.acceptEncodingHeader] = 'identity';
      int? totalSize;
      var sessionBytes = 0;
      _speedTrackers[key] = _SpeedTracker();
      while (!task.cancelToken.isCancelled) {
        Response<ResponseBody> response;
        try {
          response = await _http.getStream(
            videoUrl,
            headers: {
              ...requestHeaders,
              if (received > 0) HttpHeaders.rangeHeader: 'bytes=$received-',
              if (received > 0) HttpHeaders.ifRangeHeader: ?strongETag,
            },
            receiveTimeout: const Duration(minutes: 30),
            cancelToken: task.cancelToken,
          );
        } on NetworkException catch (e) {
          if (task.cancelToken.isCancelled) break;
          if (e.statusCode != HttpStatus.requestedRangeNotSatisfiable ||
              received == 0) {
            rethrow;
          }
          final cause = e.rawError;
          final headers = cause is DioException ? cause.response?.headers : null;
          final range = headers?[HttpHeaders.contentRangeHeader]?.singleOrNull;
          // Length alone cannot identify a previously downloaded resource.
          if (totalSize == null &&
              strongETag != null &&
              headers?[HttpHeaders.etagHeader]?.singleOrNull == strongETag &&
              range?.trim().toLowerCase() == 'bytes */$received') {
            break;
          }
          await discardPrefix();
          if (totalSize != null) rethrow;
          continue;
        }

        if (task.cancelToken.isCancelled) break;
        final encodings =
            response.headers[HttpHeaders.contentEncodingHeader] ?? const <String>[];
        final encoded = encodings
            .expand((value) => value.split(','))
            .map((value) => value.trim().toLowerCase())
            .any((value) => value.isNotEmpty && value != 'identity');
        // dart:io only decodes a single, literal gzip content coding.
        if (encoded &&
            (response.statusCode != HttpStatus.ok || encodings.singleOrNull != 'gzip')) {
          throw const HttpException('服务器返回了不支持的视频内容编码');
        }
        final contentLength = int.tryParse(
            response.headers.value(HttpHeaders.contentLengthHeader) ?? '');
        final etag = response.headers[HttpHeaders.etagHeader]?.singleOrNull;
        final responseTag = etag != null && _strongETagPattern.hasMatch(etag)
            ? etag
            : null;
        final int? expectedEnd;
        if (response.statusCode == HttpStatus.partialContent) {
          final range = _readPartialRange(response.headers, received);
          if ((totalSize != null && range.total != totalSize) ||
              (strongETag != null && responseTag != strongETag)) {
            // A retry must not combine the old prefix with a different file.
            await discardPrefix();
            throw const HttpException('无法确认续传内容与已有视频一致，请重新下载');
          }
          expectedEnd = range.end + 1;
          totalSize = range.total;
          if (contentLength != null && contentLength != expectedEnd - received) {
            throw const HttpException('视频分段响应与声明的字节范围不符');
          }
        } else if (response.statusCode == HttpStatus.ok) {
          // A server that ignores Range sends the entire representation.
          if (contentLength == 0) throw const HttpException('视频响应为空');
          received = 0;
          totalSize = encoded ? null : contentLength;
          expectedEnd = totalSize;
        } else {
          throw HttpException('服务器返回了意外的下载状态码 ${response.statusCode}');
        }

        RandomAccessFile? raf;
        try {
          await for (final chunk in response.data!.stream) {
            if (task.cancelToken.isCancelled) break;
            if (chunk.isEmpty) continue;
            if (expectedEnd != null && chunk.length > expectedEnd - received) {
              throw const HttpException('视频响应超过声明的字节范围');
            }
            if (raf == null) {
              // Keep the old prefix until a replacement actually delivers data.
              raf = await tmpFile.open(
                  mode: received == 0 ? FileMode.write : FileMode.append);
              if (received == 0) {
                episode.totalBytes = 0;
                episode.progressPercent = 0;
                await validator.clear();
                // A later range cannot certify bytes already on disk.
                strongETag = encoded ? null : responseTag;
                if (strongETag case final tag?) await validator.save(tag);
              }
            }
            await raf.writeFrom(chunk);
            received += chunk.length;
            sessionBytes += chunk.length;
            episode.totalBytes = received;
            episode.progressPercent =
                totalSize != null && totalSize > 0 ? received / totalSize : 0;
            _speedTrackers[key]?.update(sessionBytes);
            _notifyProgress(task, episode);
          }
        } on DioException catch (e) {
          if (!task.cancelToken.isCancelled) {
            throw await NetworkErrorMapper.mapException(e);
          }
        } on IOException {
          if (!task.cancelToken.isCancelled) rethrow;
        } finally {
          await raf?.close();
        }
        if (task.cancelToken.isCancelled) break;
        if (received == 0 || (expectedEnd != null && received != expectedEnd)) {
          throw const HttpException('视频响应结束时未收到声明的全部字节');
        }
        if (totalSize == null || received == totalSize) break;
      }

      if (task.isPaused || task.cancelToken.isCancelled) {
        if (task.isPaused) {
          episode.status = DownloadStatus.paused;
        }
        _notifyProgress(task, episode);
        return;
      }

      await tmpFile.rename(filePath);
      // An orphaned validator is ignored when there is no temporary file.
      try {
        await validator.clear();
      } on FileSystemException catch (e) {
        KazumiLogger().w('DownloadManager: cannot remove direct file validator',
            error: e);
      }

      episode.status = DownloadStatus.completed;
      episode.localM3u8Path = filePath;
      episode.downloadedSegments = 1;
      episode.progressPercent = 1.0;
      episode.completedAt = DateTime.now();
      episode.totalBytes = await File(filePath).length();
      _notifyProgress(task, episode);

      KazumiLogger().i(
        'DownloadManager: episode ${task.episodeId} completed (direct download). '
        '${(episode.totalBytes / 1024 / 1024).toStringAsFixed(1)} MB',
      );
    } on _InsufficientStorageException catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage =
          '存储空间不足 (可用: ${fmt.formatBytes(e.availableBytes)})';
      _notifyProgress(task, episode);
      KazumiLogger().w('DownloadManager: insufficient storage space', error: e);
    } on FileSystemException catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage = _getStorageErrorMessage(e);
      _notifyProgress(task, episode);
      KazumiLogger().e('DownloadManager: file system error', error: e);
    } on NetworkException catch (e) {
      if (task.cancelToken.isCancelled || e.type == NetworkExceptionType.cancel) {
        if (task.isPaused) {
          episode.status = DownloadStatus.paused;
        }
      } else {
        episode.status = DownloadStatus.failed;
        episode.errorMessage = e.message;
      }
      _notifyProgress(task, episode);
    } catch (e) {
      episode.status = DownloadStatus.failed;
      episode.errorMessage = e.toString();
      _notifyProgress(task, episode);
      KazumiLogger()
          .e('DownloadManager: direct file download failed', error: e);
    } finally {
      // Stop an unread response body when its headers or bytes were rejected.
      if (episode.status == DownloadStatus.failed) {
        task.cancelToken.cancel('direct download failed');
      }
    }
  }

  void _onTaskComplete(DownloadTask task) {
    final key = _taskKey(task.recordKey, task.episodeId);
    // A retry may already own this key while the cancelled task is unwinding.
    if (_activeTasks[key] == null || identical(_activeTasks[key], task)) {
      _activeTasks.remove(key);
      _speedTrackers.remove(key);
    }
    _runningCount--;
    _processQueue();
  }

  void _notifyProgress(DownloadTask task, DownloadEpisode episode) {
    final key = _taskKey(task.recordKey, task.episodeId);
    // Cancelled or superseded tasks no longer own the episode.
    if (!identical(_activeTasks[key], task)) return;
    final speed = _speedTrackers[key]?.currentSpeed ?? 0.0;
    onProgress?.call(task.recordKey, task.episodeId, episode, speed);
  }

  // Only ignore a paired expiring token. Keep opaque query values such as
  // video IDs, the host and the path. Requests always use the original URL.
  String _playlistResource(String url) {
    if (!url.contains('token=') || !url.contains('expires=')) return url;
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final fields = uri.query.split('&');
    final token = fields.where((p) => p.startsWith('token=')).singleOrNull;
    final expiry = fields.where((p) => p.startsWith('expires=')).singleOrNull;
    if (token == null || expiry == null ||
        int.tryParse(expiry.substring('expires='.length)) == null) {
      return url;
    }
    fields.remove(token);
    fields.remove(expiry);
    return uri.replace(query: fields.join('&')).toString();
  }

  Future<M3u8MediaPlaylist> _resolveMediaPlaylist(String content, String url,
      Map<String, String> headers, CancelToken cancelToken,
      {required bool strict}) async {
    final playlist = M3u8Parser.parseMediaPlaylist(content, url);
    // Some sources nest the actual content in further m3u8 references.
    final segments = await M3u8Parser.resolveNestedSegments(
      playlist.segments,
      (url) async {
        try {
          return await _fetchM3u8(url, headers, cancelToken);
        } on NetworkException catch (e) {
          if (!strict && e.statusCode == HttpStatus.notFound) return null;
          rethrow;
        }
      },
      strict: strict,
    );
    return M3u8MediaPlaylist(
      segments: segments,
      targetDuration: playlist.targetDuration,
      isVod: playlist.isVod,
    );
  }

  Future<String> _fetchM3u8(
      String url, Map<String, String> headers, CancelToken cancelToken) async {
    if (path.isAbsolute(url)) return File(url).readAsString();
    final fetchToken = CancelToken();
    unawaited(cancelToken.whenCancel.then(fetchToken.cancel));

    if (cancelToken.isCancelled) {
      throw NetworkException(
        type: NetworkExceptionType.cancel,
        message: '请求已被取消，请重新请求',
      );
    }

    try {
      final content = await _http.getPlain(
        url,
        headers: headers,
        receiveTimeout: const Duration(seconds: 15),
        cancelToken: fetchToken,
        onReceiveProgress: (received, total) {
          if (received > 2 * 1024 * 1024) {
            fetchToken.cancel('too large');
          }
        },
      );

      final trimmed = content.trimLeft();
      if (!trimmed.startsWith('#EXTM3U')) {
        throw _NotM3u8Exception('URL 不是 M3U8 播放列表');
      }

      return content;
    } on NetworkException catch (e) {
      if (cancelToken.isCancelled) rethrow;
      if (e.type == NetworkExceptionType.cancel) {
        throw _NotM3u8Exception('响应过大，非 M3U8 播放列表');
      }
      rethrow;
    }
  }

  Future<void> _downloadByteRange(
    String url,
    String savePath,
    M3u8ByteRange range,
    Map<String, String> headers,
    CancelToken cancelToken,
  ) async {
    final requestToken = CancelToken();
    unawaited(cancelToken.whenCancel.then(requestToken.cancel));
    final lastByte = range.offset + range.length - 1;
    try {
      final response = await _http.getStream(
        url,
        headers: {
          ...headers,
          HttpHeaders.rangeHeader: 'bytes=${range.offset}-$lastByte',
          HttpHeaders.acceptEncodingHeader: 'identity',
        },
        cancelToken: requestToken,
      );
      if (_readPartialRange(response.headers, range.offset).end != lastByte) {
        throw const HttpException('服务器返回的视频字节范围不一致，无法继续下载');
      }
      final file = await File(savePath).open(mode: FileMode.write);
      try {
        await for (final chunk in response.data!.stream) {
          await file.writeFrom(chunk);
        }
        if (await file.length() != range.length) {
          throw const HttpException('视频分段响应与声明的字节范围不符');
        }
      } finally {
        await file.close();
      }
    } catch (_) {
      // Only cancelling the request stops an unread response body.
      requestToken.cancel();
      rethrow;
    }
  }

  Future<int> _downloadSegmentWithRetry(
    String url,
    String savePath,
    Map<String, String> headers,
    CancelToken cancelToken, {
    M3u8ByteRange? range,
    int maxRetries = 3,
  }) async {
    final tmpPath = '$savePath.tmp';
    int retryCount = 0;
    while (true) {
      try {
        if (range != null) {
          await _downloadByteRange(url, tmpPath, range, headers, cancelToken);
        } else {
          await _http.download(
            url,
            tmpPath,
            headers: headers,
            cancelToken: cancelToken,
          );
        }
        await File(tmpPath).rename(savePath);
        return await File(savePath).length();
      } catch (e) {
        try {
          final tmpFile = File(tmpPath);
          if (await tmpFile.exists()) await tmpFile.delete();
        } catch (_) {}
        if (cancelToken.isCancelled) rethrow;
        retryCount++;
        if (retryCount >= maxRetries) rethrow;
        final delay = Duration(seconds: [1, 3, 9][retryCount - 1]);
        await Future.any([Future.delayed(delay), cancelToken.whenCancel]);
        if (cancelToken.isCancelled) rethrow;
      }
    }
  }

  @override
  Future<void> deleteEpisodeFiles(
    DownloadRecord record,
    DownloadEpisode episode,
  ) async {
    final directory = await _episodeDirForDeletion(record, episode);
    if (directory != null) await _deleteEpisodeDir(directory);
  }

  Future<void> _deleteEpisodeDir(String directory) async {
    final dir = Directory(directory);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }

  @override
  Future<void> deleteRecordFiles(DownloadRecord record) async {
    // Resolve every location before deleting anything: a later episode may
    // require a download root whose access could not be restored.
    final directories = <String>{};
    for (final episode in record.episodes.values) {
      final directory = await _episodeDirForDeletion(record, episode);
      if (directory != null) directories.add(directory);
    }
    for (final directory in directories) {
      await _deleteEpisodeDir(directory);
    }

    for (final parentDir in directories.map(path.dirname).toSet()) {
      try {
        await Directory(parentDir).delete();
      } on FileSystemException {
        // Parent is missing or still holds other files; leave it.
      }
    }
  }

  @override
  String? getLocalVideoPath(DownloadEpisode? episode) {
    if (episode == null) return null;
    if (episode.status != DownloadStatus.completed) return null;
    if (episode.localM3u8Path.isEmpty) return null;
    final file = File(episode.localM3u8Path);
    if (!file.existsSync()) return null;
    return episode.localM3u8Path;
  }
}

class _Semaphore {
  final int maxCount;
  int _currentCount = 0;
  final _waitQueue = <Completer<void>>[];

  _Semaphore(this.maxCount);

  Future<void> acquire() async {
    if (_currentCount < maxCount) {
      _currentCount++;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.add(completer);
    return completer.future;
  }

  void release() {
    if (_waitQueue.isNotEmpty) {
      final completer = _waitQueue.removeAt(0);
      completer.complete();
    } else {
      _currentCount--;
    }
  }
}
