import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/services/download/background_download_service.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/utils/episode_url.dart';
import 'package:kazumi/utils/format.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_source/services.dart';
import 'package:kazumi/request/apis/danmaku_api.dart';
import 'package:mobx/mobx.dart';
import 'package:path/path.dart' as path;

import 'package:kazumi/utils/async_serial_queue.dart';

part 'download_controller.g.dart';

class DownloadController = _DownloadController with _$DownloadController;

abstract class _DownloadController with Store {
  _DownloadController(
    this._repository,
    this._downloadManager,
    this._pluginsController,
  );

  final IDownloadRepository _repository;
  final IDownloadManager _downloadManager;
  final PluginsController _pluginsController;
  final _backgroundService = BackgroundDownloadService();
  final _resolverPool = VideoSourceResolverPool();

  @observable
  ObservableList<DownloadRecord> records = ObservableList<DownloadRecord>();
  final ObservableMap<String, DownloadRecord> _recordByKey =
      ObservableMap<String, DownloadRecord>();

  final _admissions = AsyncSerialQueue();
  final List<_ResolveRequest> _resolveQueue = [];
  final Map<String, VideoSourceResolverLease> _activeResolveLeases = {};
  bool _isBackgroundServiceInitialized = false;

  Future<void> init() async {
    _replaceRecords(_repository.getAllRecords());

    // Reset any incomplete states to 'paused' on startup
    // This includes 'pending' because the in-memory queue is lost on restart
    var resetIncompleteRecords = false;
    for (final record in records) {
      bool changed = false;
      for (final entry in record.episodes.entries) {
        if (DownloadStatus.isActive(entry.value.status)) {
          entry.value.status = DownloadStatus.paused;
          changed = true;
        }
      }
      if (changed) {
        resetIncompleteRecords = true;
        await _repository.putRecord(record);
      }
    }
    if (resetIncompleteRecords) {
      _replaceRecords(_repository.getAllRecords());
    }

    // 将旧 Hive danmakuData 迁移到独立文件，防止 Hive compact 时 OOM
    await _migrateDanmakuDataToFiles();

    _downloadManager.onProgress = _onDownloadProgress;
    await _initBackgroundService();
  }

  /// 启动时将所有旧 Hive danmakuData 迁移到独立文件并清空 Hive 字段
  Future<void> _migrateDanmakuDataToFiles() async {
    int migratedCount = 0;
    for (final record in records) {
      bool recordChanged = false;
      for (final entry in record.episodes.entries) {
        final episode = entry.value;
        if (episode.danmakuData.isEmpty || episode.downloadDirectory.isEmpty) {
          continue;
        }
        try {
          // danmakuData 已经是弹幕数组的 JSON 字符串，直接拼接成新格式写入
          // 避免 jsonDecode → DanmakuEntry.fromJson × N → toJson × N → jsonEncode 的开销
          final file = File(_danmakuFilePath(episode.downloadDirectory));
          await file.writeAsString(
              '{"danDanBangumiID":${episode.danDanBangumiID},"danmakus":${episode.danmakuData}}');
          episode.danmakuData = '';
          recordChanged = true;
          migratedCount++;
        } catch (e) {
          KazumiLogger().w(
              'DownloadController: danmaku migration failed for episode ${entry.key}',
              error: e);
        }
      }
      if (recordChanged) {
        await _repository.putRecord(record);
      }
    }
    if (migratedCount > 0) {
      KazumiLogger().i(
          'DownloadController: migrated danmaku data for $migratedCount episodes');
    }
  }

  Future<void> _initBackgroundService() async {
    if (!_backgroundService.isSupported) return;
    if (_isBackgroundServiceInitialized) return;

    await _backgroundService.init();
    _backgroundService.onPauseAll = pauseAllDownloads;
    _backgroundService.addTaskDataCallback(_onTaskData);
    _isBackgroundServiceInitialized = true;
  }

  void _onTaskData(Object data) {
    if (data is Map) {
      final action = data['action'];
      if (action == 'button_pressed') {
        _backgroundService.handleNotificationAction(data['id'] as String);
      } else if (action == 'navigate_to_download') {
        _backgroundService.handleNavigateToDownload();
      }
    }
  }

  final Map<String, double> _speeds = {};
  final _backgroundNotificationUpdater = _LatestAsyncRunner();
  DateTime _lastUiUpdateTime = DateTime.now();
  static const _uiUpdateInterval = Duration(milliseconds: 500);

  void _onDownloadProgress(
    String recordKey,
    int episodeId,
      DownloadEpisode episode, double speed) {
    final record = _repository.getRecord(recordKey);
    if (record == null ||
        record.episodes[episodeId]?.episodePageUrl != episode.episodePageUrl) {
      return;
    }
    _repository.updateEpisode(recordKey, episodeId, episode);

    // 下载目录在实际开始下载时才创建，排队或暂停后恢复的剧集统一在完成时缓存弹幕
    if (episode.status == DownloadStatus.completed &&
        GStorage.getSetting(SettingsKeys.downloadDanmaku)) {
      _fetchAndCacheDanmakuAsync(
        record.bangumiId,
        episode.episodeNumber,
        episode.downloadDirectory,
      );
    }

    final key = '${recordKey}_$episodeId';

    final isFinalState = episode.status == DownloadStatus.completed ||
        episode.status == DownloadStatus.failed ||
        episode.status == DownloadStatus.paused;
    if (isFinalState) {
      _speeds.remove(key);
    } else {
      _speeds[key] = speed;
    }

    final now = DateTime.now();
    if (isFinalState ||
        now.difference(_lastUiUpdateTime) >= _uiUpdateInterval) {
      _lastUiUpdateTime = now;
      _refreshRecord(recordKey);
      _queueBackgroundNotificationUpdate();
    }
  }

  void _queueBackgroundNotificationUpdate() {
    _backgroundNotificationUpdater.schedule(() async {
      try {
        await _updateBackgroundNotification();
      } catch (e) {
        KazumiLogger().w(
          'DownloadController: background notification update failed',
          error: e,
        );
      }
    });
  }

  Future<void> _updateBackgroundNotification() async {
    if (!_backgroundService.isRunning) return;

    final stats = _getDownloadStats();
    if (!stats.hasWork) {
      await _backgroundService.stopService();
      return;
    }

    var totalSpeed = 0.0;
    for (final key in stats.activeKeys) {
      totalSpeed += _speeds[key] ?? 0;
    }

    await _backgroundService.updateProgress(
      activeCount: stats.activeCount,
      totalCount: stats.totalCount,
      overallProgress: stats.overallProgress,
      speedText: formatSpeed(totalSpeed),
    );
  }

  Future<void> _startBackgroundServiceIfNeeded() async {
    if (!_backgroundService.isSupported || _backgroundService.isRunning) return;

    final started = await _backgroundService.startService();
    if (started) {
      KazumiLogger().i('DownloadController: background service started');
    }
  }

  _DownloadStats _getDownloadStats() {
    var activeCount = 0;
    var pendingCount = 0;
    var totalCount = 0;
    var totalProgress = 0.0;
    final activeKeys = <String>{};

    for (final record in _repository.getAllRecords()) {
      for (final entry in record.episodes.entries) {
        final episode = entry.value;
        if (episode.status == DownloadStatus.downloading) {
          activeCount++;
          totalCount++;
          totalProgress += episode.progressPercent;
          activeKeys.add('${record.key}_${entry.key}');
        } else if (episode.status == DownloadStatus.resolving ||
            episode.status == DownloadStatus.pending) {
          pendingCount++;
          totalCount++;
        }
      }
    }

    return _DownloadStats(
      activeCount: activeCount,
      pendingCount: pendingCount,
      totalCount: totalCount,
      overallProgress: totalCount > 0 ? totalProgress / totalCount : 0.0,
      activeKeys: activeKeys,
    );
  }

  double getSpeed(String recordKey, int episodeId) {
    final key = '${recordKey}_$episodeId';
    return _speeds[key] ?? 0.0;
  }

  @action
  void refreshRecords() {
    _replaceRecords(_repository.getAllRecords());
  }

  void _replaceRecords(List<DownloadRecord> nextRecords) {
    runInAction(() {
      records
        ..clear()
        ..addAll(nextRecords.map(_cloneRecord));

      _recordByKey
        ..clear()
        ..addEntries(nextRecords.map(
          (record) => MapEntry(record.key, _cloneRecord(record)),
        ));
    });
  }

  void _refreshRecord(String recordKey) {
    final record = _repository.getRecord(recordKey);
    runInAction(() {
      if (record == null || record.episodes.isEmpty) {
        _recordByKey.remove(recordKey);
        records.removeWhere((item) => item.key == recordKey);
        return;
      }

      _recordByKey[recordKey] = _cloneRecord(record);
      final recordIndex = records.indexWhere((item) => item.key == recordKey);
      if (recordIndex == -1) {
        records.add(_cloneRecord(record));
      } else {
        records[recordIndex] = _cloneRecord(record);
      }
    });
  }

  DownloadRecord? getRecordSnapshot(String recordKey) =>
      _recordByKey[recordKey];

  DownloadRecord _cloneRecord(DownloadRecord record) {
    return DownloadRecord(
      record.bangumiId,
      record.bangumiName,
      record.bangumiCover,
      record.pluginName,
      record.episodes.map(
        (episodeNumber, episode) => MapEntry(
          episodeNumber,
          _cloneEpisode(episode),
        ),
      ),
      record.createdAt,
      sourceId: record.sourceId,
      sourceTitle: record.sourceTitle,
    );
  }

  DownloadEpisode _cloneEpisode(DownloadEpisode episode) {
    return DownloadEpisode(
      episode.episodeNumber,
      episode.episodeName,
      episode.road,
      episode.status,
      episode.progressPercent,
      episode.totalSegments,
      episode.downloadedSegments,
      episode.localM3u8Path,
      episode.downloadDirectory,
      episode.networkM3u8Url,
      episode.completedAt,
      episode.errorMessage,
      episode.totalBytes,
      episode.episodePageUrl,
      storageId: episode.storageId,
      danmakuData: episode.danmakuData,
      danDanBangumiID: episode.danDanBangumiID,
    );
  }

  Plugin? _findPlugin(String pluginName) {
    for (final plugin in _pluginsController.pluginList) {
      if (plugin.name == pluginName) return plugin;
    }
    return null;
  }

  /// Legacy records have no source ID. Only an exact page match can link them
  /// to a download in the selected source.
  Iterable<(String, DownloadEpisode, String)> _sourceEpisodes(
    int bangumiId,
    String pluginName,
    String sourceId, {
    bool observe = false,
  }) sync* {
    final plugin = _findPlugin(pluginName);
    final relative = plugin?.sourceIdentity(sourceId) ?? sourceId;
    for (final source in <String?>{sourceId, relative, null}) {
      final key = DownloadRecord.keyFor(bangumiId, pluginName, source);
      final record =
          observe ? getRecordSnapshot(key) : _repository.getRecord(key);
      if (record == null) continue;
      for (final episode in record.episodes.values) {
        final page = episode.episodePageUrl;
        if (page.isEmpty) continue;
        yield (key, episode, episodeUrlKey(plugin?.buildFullUrl(page) ?? page));
      }
    }
  }

  bool _isQueued(DownloadEpisode episode) =>
      episode.status == DownloadStatus.completed ||
      DownloadStatus.isActive(episode.status);

  Map<String, DownloadEpisode> episodesByPage(
    int bangumiId,
    String pluginName,
    String sourceId,
  ) {
    final downloads = <String, DownloadEpisode>{};
    for (final (_, episode, pageKey)
        in _sourceEpisodes(bangumiId, pluginName, sourceId, observe: true)) {
      downloads.putIfAbsent(pageKey, () => episode);
    }
    return downloads;
  }

  Set<String> queuedPageKeys(
    int bangumiId,
    String pluginName,
    String sourceId,
  ) => {
    for (final (_, episode, pageKey)
        in _sourceEpisodes(bangumiId, pluginName, sourceId))
      if (_isQueued(episode)) pageKey,
  };

  String? getLocalVideoPath(DownloadEpisode episode) =>
      _downloadManager.getLocalVideoPath(episode);

  /// 弹幕文件路径
  String _danmakuFilePath(String downloadDirectory) {
    return '$downloadDirectory/danmaku.json';
  }

  /// 从文件读取弹幕数据
  /// 支持新格式 (带 danDanBangumiID 的 wrapper) 和旧格式 (纯数组)
  Future<({List<DanmakuEntry> danmakus, int danDanBangumiID})?>
      _readDanmakuFromFile(String downloadDirectory) async {
    if (downloadDirectory.isEmpty) return null;
    final file = File(_danmakuFilePath(downloadDirectory));
    if (!await file.exists()) return null;
    try {
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is List) {
        // 旧格式：纯弹幕数组
        final danmakus =
            decoded.map((json) => DanmakuEntry.fromJson(json)).toList();
        return (danmakus: danmakus, danDanBangumiID: 0);
      } else if (decoded is Map<String, dynamic>) {
        // 新格式：带 danDanBangumiID 的 wrapper
        final danDanBangumiID = decoded['danDanBangumiID'] as int? ?? 0;
        final List<dynamic> jsonList = decoded['danmakus'] as List? ?? [];
        final danmakus =
            jsonList.map((json) => DanmakuEntry.fromJson(json)).toList();
        return (danmakus: danmakus, danDanBangumiID: danDanBangumiID);
      }
      return null;
    } catch (e) {
      KazumiLogger()
          .w('DownloadController: failed to read danmaku file', error: e);
      return null;
    }
  }

  /// 写入弹幕数据到文件 (新格式，包含 danDanBangumiID)
  Future<void> _writeDanmakuToFile(String downloadDirectory,
      List<DanmakuEntry> danmakus, int danDanBangumiID) async {
    if (downloadDirectory.isEmpty) return;
    final file = File(_danmakuFilePath(downloadDirectory));
    final wrapper = {
      'danDanBangumiID': danDanBangumiID,
      'danmakus': danmakus.map((d) => d.toJson()).toList(),
    };
    await file.writeAsString(jsonEncode(wrapper));
  }

  Future<List<DanmakuEntry>?> getCachedDanmakus(
    String recordKey,
    int episodeId,
  ) async {
    final episode = _repository.getRecord(recordKey)?.episodes[episodeId];
    if (episode == null) return null;

    // 从文件读取
    final fromFile = await _readDanmakuFromFile(episode.downloadDirectory);
    if (fromFile != null && fromFile.danmakus.isNotEmpty) {
      return fromFile.danmakus;
    }

    return null;
  }

  Future<void> updateCachedDanmakus(
    String recordKey,
    int episodeId,
    List<DanmakuEntry> danmakus,
    int danDanBangumiID,
  ) async {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;
    final episode = record.episodes[episodeId];
    if (episode == null) return;

    try {
      // 写入独立文件而非 Hive
      await _writeDanmakuToFile(
          episode.downloadDirectory, danmakus, danDanBangumiID);
      // 确保 Hive 中不存储弹幕大数据
      if (episode.danmakuData.isNotEmpty) {
        episode.danmakuData = '';
        await _repository.updateEpisode(recordKey, episodeId, episode);
      }
      KazumiLogger().i(
        'DownloadController: updated cached danmakus for episode $episodeId',
      );
    } catch (e) {
      KazumiLogger()
          .w('DownloadController: failed to update cached danmaku', error: e);
    }
  }

  Future<bool> startDownload({
    required int bangumiId,
    required String bangumiName,
    required String bangumiCover,
    required String pluginName,
    required String sourceId,
    required String sourceTitle,
    required int episodeNumber,
    required String episodeName,
    required int road,
    required String episodePageUrl,
  }) => _admissions.run(() async {
    if (episodePageUrl.isEmpty) return false;
    final plugin = _findPlugin(pluginName);
    final source = plugin?.sourceIdentity(sourceId) ?? sourceId;
    final page = ruleRelativeUrl(plugin?.baseUrl ?? '', episodePageUrl);
    final recordKey = DownloadRecord.keyFor(bangumiId, pluginName, source);
    final pageKey = episodeUrlKey(plugin?.buildFullUrl(page) ?? page);
    (String, int)? retry;
    for (final (key, episode, savedKey)
        in _sourceEpisodes(bangumiId, pluginName, sourceId)) {
      if (savedKey != pageKey) continue;
      if (_isQueued(episode)) return false;
      retry ??= (key, episode.id);
    }
    if (retry case (final key, final id)) {
      await retryDownload(recordKey: key, episodeId: id, reselected: true);
      return true;
    }

    final record = _repository.getRecord(recordKey) ??
        DownloadRecord(
          bangumiId,
          bangumiName,
          bangumiCover,
          pluginName,
          {},
          DateTime.now(),
          sourceId: source,
          sourceTitle: sourceTitle,
        );

    final episodeId = record.availableEpisodeId(episodeNumber);
    final episode = DownloadEpisode(
      episodeNumber,
      episodeName,
      road,
      DownloadStatus.resolving,
      0.0,
      0,
      0,
      '',
      '',
      '',
      null,
      '',
      0,
      page,
      storageId: episodeId,
    );

    record.episodes[episodeId] = episode;
    await _repository.putRecord(record);
    _refreshRecord(recordKey);

    _resolveQueue.add(_ResolveRequest(
      recordKey: recordKey,
      bangumiId: bangumiId,
      pluginName: pluginName,
      episodeId: episodeId,
      episodePageUrl: page,
    ));
    _processResolveQueue();
    return true;
  });

  void _processResolveQueue() {
    if (_resolveQueue.isEmpty) return;

    _resolverPool.resize(
      GStorage.getSetting(SettingsKeys.downloadParallelEpisodes),
    );

    var index = 0;
    while (index < _resolveQueue.length) {
      final request = _resolveQueue[index];
      final key = _resolveTaskKey(request.recordKey, request.episodeId);

      if (_activeResolveLeases.containsKey(key)) {
        index++;
        continue;
      }

      final lease = _resolverPool.tryAcquire(key);
      if (lease == null) return;

      _resolveQueue.removeAt(index);
      _activeResolveLeases[key] = lease;
      unawaited(_resolveAndEnqueue(request, lease));
    }
  }

  Future<void> _resolveAndEnqueue(
      _ResolveRequest request, VideoSourceResolverLease lease) async {
    final key = _resolveTaskKey(request.recordKey, request.episodeId);
    var wasCancelled = false;

    try {
      final plugin = _findPlugin(request.pluginName);
      if (plugin == null) {
        _failEpisode(
          request.recordKey,
          request.episodeId,
            '找不到插件 ${request.pluginName}');
        return;
      }

      final record = _repository.getRecord(request.recordKey);
      if (record == null) return;
      final episode = record.episodes[request.episodeId];
      if (episode == null) return;

      if (episode.status != DownloadStatus.resolving) return;

      final fullUrl = plugin.buildFullUrl(request.episodePageUrl);

      KazumiLogger().i(
        'DownloadController: resolving video URL for episode ${request.episodeId} from $fullUrl',
      );

      String? m3u8Url;
      try {
        if (lease.isCancelled) {
          throw const VideoSourceCancelledException();
        }
        final source = await lease.resolve(
          fullUrl,
          useLegacyParser: plugin.useLegacyParser,
          timeout: const Duration(seconds: 30),
        );
        m3u8Url = source.url;
      } on VideoSourceTimeoutException {
        if (lease.isCancelled) {
          wasCancelled = true;
        } else {
          KazumiLogger().w('DownloadController: WebView resolution timed out');
        }
      } on VideoSourceCancelledException {
        wasCancelled = true;
        KazumiLogger().i('DownloadController: WebView resolution cancelled');
      } catch (e) {
        if (lease.isCancelled) {
          wasCancelled = true;
        } else {
          lease.retire();
          KazumiLogger()
              .e('DownloadController: WebView resolution failed', error: e);
        }
      }

      if (wasCancelled || lease.isCancelled) {
        return;
      }

      if (m3u8Url == null || m3u8Url.isEmpty) {
        _failEpisode(request.recordKey, request.episodeId, '解析视频源超时');
        return;
      }

      KazumiLogger().i(
        'DownloadController: resolved M3U8 URL for episode ${request.episodeId}: $m3u8Url',
      );

      final freshRecord = _repository.getRecord(request.recordKey);
      if (freshRecord == null) return;
      final freshEpisode = freshRecord.episodes[request.episodeId];
      if (freshEpisode == null) return;

      if (freshEpisode.status != DownloadStatus.resolving) return;

      // Local sniffed playlists are single-use, so retries resolve again.
      freshEpisode.networkM3u8Url = path.isAbsolute(m3u8Url) ? '' : m3u8Url;
      freshEpisode.status = DownloadStatus.downloading;
      await _repository.updateEpisode(
        request.recordKey,
        request.episodeId,
        freshEpisode,
      );
      _refreshRecord(request.recordKey);

      await _startBackgroundServiceIfNeeded();

      final httpHeaders = plugin.buildHttpHeaders();
      bool adBlockerEnabled =
          _repository.getForceAdBlocker() || plugin.adBlocker;

      await _enqueue(DownloadRequest(
        recordKey: request.recordKey,
        bangumiId: request.bangumiId,
        pluginName: request.pluginName,
        episodeId: request.episodeId,
        m3u8Url: m3u8Url,
        httpHeaders: httpHeaders,
        adBlockerEnabled: adBlockerEnabled,
        episode: freshEpisode,
      ));
    } finally {
      _releaseResolveLease(key, lease);
    }
  }

  /// Also publishes the pending status set while every slot is taken.
  Future<void> _enqueue(DownloadRequest request) async {
    await _downloadManager.enqueue(request);
    _refreshRecord(request.recordKey);
  }

  void _releaseResolveLease(String key, VideoSourceResolverLease lease) {
    if (_activeResolveLeases[key] == lease) {
      _activeResolveLeases.remove(key);
    }
    _resolverPool.release(lease);
    _processResolveQueue();
  }

  String _resolveTaskKey(String recordKey, int episodeId) =>
      '${recordKey.length}:$recordKey:$episodeId';

  bool _resolveTaskKeyBelongsToRecord(String key, String recordKey) =>
      key.startsWith('${recordKey.length}:$recordKey:');

  void _cancelResolve(String recordKey, int episodeId) {
    final key = _resolveTaskKey(recordKey, episodeId);
    _resolveQueue.removeWhere(
      (r) => r.recordKey == recordKey && r.episodeId == episodeId,
    );
    _activeResolveLeases.remove(key)?.cancel();
    _resolverPool.cancel(key);
  }

  void _cancelResolveRecord(String recordKey) {
    _resolveQueue.removeWhere((r) => r.recordKey == recordKey);
    final activeKeys = _activeResolveLeases.keys
        .where((key) => _resolveTaskKeyBelongsToRecord(key, recordKey))
        .toList();
    for (final key in activeKeys) {
      _activeResolveLeases.remove(key)?.cancel();
      _resolverPool.cancel(key);
    }
  }

  void _cancelAllResolves() {
    _resolveQueue.clear();
    for (final lease in _activeResolveLeases.values.toList()) {
      lease.cancel();
    }
    _activeResolveLeases.clear();
    _resolverPool.cancelAll();
  }

  void _fetchAndCacheDanmakuAsync(
      int bangumiId, int episodeNumber, String downloadDirectory) {
    Future(() async {
      try {
        KazumiLogger().i(
            'DownloadController: fetching danmaku for episode $episodeNumber (async)');

        // 获取 DanDan 番剧 ID
        final danDanBangumiID =
            await DanmakuApi.getDanDanBangumiIDByBgmBangumiID(bangumiId);
        if (danDanBangumiID == 0) {
          KazumiLogger().w(
              'DownloadController: failed to get DanDan bangumiID for $bangumiId');
          return;
        }

        // 获取弹幕列表
        final danmakus =
            await DanmakuApi.getDanDanmaku(danDanBangumiID, episodeNumber);
        if (danmakus.isEmpty) {
          KazumiLogger().i(
              'DownloadController: no danmaku found for episode $episodeNumber');
          return;
        }

        // 写入独立文件
        await _writeDanmakuToFile(downloadDirectory, danmakus, danDanBangumiID);

        KazumiLogger().i(
            'DownloadController: cached ${danmakus.length} danmakus for episode $episodeNumber');
      } catch (e) {
        // 弹幕获取失败不影响下载
        KazumiLogger()
            .w('DownloadController: failed to fetch danmaku', error: e);
      }
    });
  }

  void _failEpisode(String recordKey, int episodeId, String message) {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;
    final episode = record.episodes[episodeId];
    if (episode == null) return;
    episode.status = DownloadStatus.failed;
    episode.errorMessage = message;
    _repository.updateEpisode(recordKey, episodeId, episode);
    _refreshRecord(recordKey);
    KazumiLogger().w('DownloadController: episode $episodeId failed: $message');
  }

  Future<void> pauseDownload(String recordKey, int episodeId) async {
    _downloadManager.pause(recordKey, episodeId);
    _cancelResolve(recordKey, episodeId);

    final record = _repository.getRecord(recordKey);
    if (record != null) {
      final episode = record.episodes[episodeId];
      if (episode != null) {
        episode.status = DownloadStatus.paused;
        await _repository.updateEpisode(recordKey, episodeId, episode);
        _refreshRecord(recordKey);
        _queueBackgroundNotificationUpdate();
      }
    }
  }

  Future<void> toggleRecordDownloads(DownloadRecord record) async {
    if (!record.episodes.values.any((e) => DownloadStatus.isActive(e.status))) {
      return resumeAllDownloads(record.key);
    }
    _cancelResolveRecord(record.key);
    await _pauseRecords([?_repository.getRecord(record.key)]);
    _queueBackgroundNotificationUpdate();
  }

  Future<void> pauseAllDownloads() async {
    KazumiLogger().i('DownloadController: pausing all downloads');

    _cancelAllResolves();
    await _pauseRecords(_repository.getAllRecords());

    await _backgroundService.stopService();
  }

  Future<void> _pauseRecords(List<DownloadRecord> records) async {
    final active = [
      for (final record in records)
        for (final MapEntry(key: number, value: episode)
            in record.episodes.entries)
          if (DownloadStatus.isActive(episode.status))
            (record.key, number, episode),
    ];
    // Stop every task first, so that none starts in a slot another one frees.
    for (final (recordKey, number, _) in active) {
      _downloadManager.pause(recordKey, number);
    }
    for (final (recordKey, number, episode) in active) {
      episode.status = DownloadStatus.paused;
      await _repository.updateEpisode(recordKey, number, episode);
    }
    refreshRecords();
  }

  Future<void> retryDownload({
    required String recordKey,
    required int episodeId,
    bool reselected = false,
  }) async {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;
    final episode = record.episodes[episodeId];
    if (episode == null) return;

    final pluginName = record.pluginName;
    final plugin = _findPlugin(pluginName);
    if (plugin == null) {
      _failEpisode(recordKey, episodeId, '找不到插件 $pluginName');
      return;
    }

    // A rule-relative page may now resolve on a new host. Retry failed or
    // reselected pages there, but keep cached media for ordinary resumes.
    final page = episode.episodePageUrl;
    if ((reselected || episode.status == DownloadStatus.failed) &&
        page.startsWith('/') && !page.startsWith('//')) {
      episode.networkM3u8Url = '';
    }
    if (episode.networkM3u8Url.isNotEmpty) {
      episode.status = DownloadStatus.downloading;
      episode.errorMessage = '';
      episode.progressPercent = 0.0;
      episode.downloadedSegments = 0;
      await _repository.updateEpisode(recordKey, episodeId, episode);
      _refreshRecord(recordKey);

      await _startBackgroundServiceIfNeeded();

      final httpHeaders = plugin.buildHttpHeaders();
      bool adBlockerEnabled =
          _repository.getForceAdBlocker() || plugin.adBlocker;

      await _enqueue(DownloadRequest(
        recordKey: recordKey,
          bangumiId: record.bangumiId,
          pluginName: pluginName,
          episodeId: episodeId,
        m3u8Url: episode.networkM3u8Url,
        httpHeaders: httpHeaders,
        adBlockerEnabled: adBlockerEnabled,
        episode: episode,
      ));
    } else {
      _cancelResolve(recordKey, episodeId);
      episode.status = DownloadStatus.resolving;
      episode.errorMessage = '';
      episode.progressPercent = 0.0;
      episode.downloadedSegments = 0;
      await _repository.updateEpisode(recordKey, episodeId, episode);
      _refreshRecord(recordKey);

      _resolveQueue.add(_ResolveRequest(
        recordKey: recordKey,
          bangumiId: record.bangumiId,
          pluginName: pluginName,
          episodeId: episodeId,
        episodePageUrl: episode.episodePageUrl,
      ));
      _processResolveQueue();
    }
  }

  Future<void> deleteRecord(String recordKey) => _admissions.run(() async {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;
    _cancelResolveRecord(recordKey);
    await _stopEpisodes(recordKey, Map.of(record.episodes));
    try {
      await _downloadManager.deleteRecordFiles(record);
      await _repository.deleteRecord(recordKey);
    } finally {
      _refreshRecord(recordKey);
      _queueBackgroundNotificationUpdate();
    }
  });

  Future<void> deleteEpisode(String recordKey, int episodeId) =>
      _admissions.run(() async {
        final record = _repository.getRecord(recordKey);
        final episode = record?.episodes[episodeId];
        if (record == null || episode == null) return;
        _cancelResolve(recordKey, episodeId);
        await _stopEpisodes(recordKey, {episodeId: episode});
        try {
          await _downloadManager.deleteEpisodeFiles(record, episode);
          await _repository.deleteEpisode(recordKey, episodeId);
    } finally {
      _refreshRecord(recordKey);
      _queueBackgroundNotificationUpdate();
    }
      });

  /// Stops downloads before their files are deleted. Active episodes are
  /// persisted as paused first, so a failed deletion leaves them resumable.
  Future<void> _stopEpisodes(
      String recordKey, Map<int, DownloadEpisode> episodes) async {
    for (final episodeNumber in episodes.keys) {
      _downloadManager.cancel(recordKey, episodeNumber);
      _speeds.remove('${recordKey}_$episodeNumber');
    }
    for (final entry in episodes.entries) {
      final episode = entry.value;
      if (DownloadStatus.isActive(episode.status)) {
        episode.status = DownloadStatus.paused;
        await _repository.updateEpisode(recordKey, entry.key, episode);
      }
    }
  }

  Future<void> priorityDownload({
    required String recordKey,
    required int episodeId,
  }) async {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;
    final episode = record.episodes[episodeId];
    if (episode == null) return;

    final pluginName = record.pluginName;
    final plugin = _findPlugin(pluginName);
    if (plugin == null) {
      _failEpisode(recordKey, episodeId, '找不到插件 $pluginName');
      return;
    }

    _cancelResolve(recordKey, episodeId);

    if (episode.networkM3u8Url.isNotEmpty) {
      episode.status = DownloadStatus.downloading;
      episode.errorMessage = '';
      await _repository.updateEpisode(recordKey, episodeId, episode);
      _refreshRecord(recordKey);

      await _startBackgroundServiceIfNeeded();

      final httpHeaders = plugin.buildHttpHeaders();
      bool adBlockerEnabled =
          _repository.getForceAdBlocker() || plugin.adBlocker;

      await _downloadManager.enqueuePriority(DownloadRequest(
        recordKey: recordKey,
          bangumiId: record.bangumiId,
          pluginName: pluginName,
          episodeId: episodeId,
        m3u8Url: episode.networkM3u8Url,
        httpHeaders: httpHeaders,
        adBlockerEnabled: adBlockerEnabled,
        episode: episode,
      ));
    } else {
      episode.status = DownloadStatus.resolving;
      episode.errorMessage = '';
      await _repository.updateEpisode(recordKey, episodeId, episode);
      _refreshRecord(recordKey);

      _resolveQueue.insert(
          0,
          _ResolveRequest(
            recordKey: recordKey,
          bangumiId: record.bangumiId,
          pluginName: pluginName,
          episodeId: episodeId,
            episodePageUrl: episode.episodePageUrl,
          ));
      _processResolveQueue();
    }
  }

  Future<void> resumeAllDownloads(String recordKey) async {
    final record = _repository.getRecord(recordKey);
    if (record == null) return;

    final incompleteEpisodes = record.episodes.entries
        .where((e) =>
            e.value.status == DownloadStatus.paused ||
            e.value.status == DownloadStatus.failed ||
            e.value.status == DownloadStatus.pending)
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    for (final entry in incompleteEpisodes) {
      await retryDownload(recordKey: recordKey, episodeId: entry.key);
    }

    if (incompleteEpisodes.isNotEmpty) {
      KazumiLogger().i(
        'DownloadController: resumed ${incompleteEpisodes.length} downloads for $recordKey',
      );
    }
  }
}

class _ResolveRequest {
  final String recordKey;
  final int bangumiId;
  final String pluginName;
  final int episodeId;
  final String episodePageUrl;

  _ResolveRequest({
    required this.recordKey,
    required this.bangumiId,
    required this.pluginName,
    required this.episodeId,
    required this.episodePageUrl,
  });
}

class _DownloadStats {
  final int activeCount;
  final int pendingCount;
  final int totalCount;
  final double overallProgress;
  final Set<String> activeKeys;

  const _DownloadStats({
    required this.activeCount,
    required this.pendingCount,
    required this.totalCount,
    required this.overallProgress,
    required this.activeKeys,
  });

  bool get hasWork => activeCount > 0 || pendingCount > 0;
}

class _LatestAsyncRunner {
  bool _isRunning = false;
  bool _needsRun = false;

  void schedule(Future<void> Function() task) {
    if (_isRunning) {
      _needsRun = true;
      return;
    }
    unawaited(_run(task));
  }

  Future<void> _run(Future<void> Function() task) async {
    _isRunning = true;
    try {
      do {
        _needsRun = false;
        await task();
      } while (_needsRun);
    } finally {
      _isRunning = false;
    }
  }
}
