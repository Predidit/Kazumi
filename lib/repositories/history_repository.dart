import 'package:hive_ce/hive.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_migration.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/history_storage_coordinator.dart';

typedef HistoryProgressSyncAppender = Future<void> Function({
  required History history,
  required int episode,
  required int road,
  required int progressMs,
  required int updatedAt,
});

typedef HistoryDeleteSyncAppender = Future<void> Function(History history);

typedef HistoryClearSyncAppender = Future<void> Function();

/// 历史记录数据访问接口
///
/// 提供观看历史相关的数据访问抽象
abstract class IHistoryRepository {
  /// 历史记录变更事件流
  ///
  /// 写入、删除、清空各推送一次。所有历史写入都经过本仓库。
  Stream<void> get changes;

  /// 获取所有历史记录（按时间倒序）
  List<History> getAllHistories();

  /// 获取特定番剧的历史记录
  ///
  /// [adapterName] 适配器名称
  /// [bangumiItem] 番剧信息
  /// 返回历史记录，不存在返回null
  History? getHistory(
    String adapterName,
    BangumiItem bangumiItem, {
    String source = '',
    String entryKind = HistoryEntryKind.online,
  });

  /// 更新或创建历史记录
  ///
  /// [identity] 播放历史身份
  /// [progress] 观看进度
  /// [duration] 视频总时长；距结尾 [nearEndWatchedThreshold] 以内的进度视为
  /// 已看完，归零保存。传 [Duration.zero] 表示时长未知，不做该判断
  Future<void> updateHistory({
    required PlaybackHistoryIdentity identity,
    required Duration progress,
    Duration duration = Duration.zero,
  });

  /// 获取上次观看的进度
  ///
  /// [bangumiItem] 番剧信息
  /// [adapterName] 适配器名称
  /// 返回观看进度，不存在返回null
  Progress? getLastWatchingProgress(
    BangumiItem bangumiItem,
    String adapterName, {
    String source = '',
    String entryKind = HistoryEntryKind.online,
  });

  /// 查找特定集数的观看进度
  ///
  /// [bangumiItem] 番剧信息
  /// [adapterName] 适配器名称
  /// [episode] 集数
  /// 返回观看进度，不存在返回null
  Progress? findProgress(
    BangumiItem bangumiItem,
    String adapterName,
    int episode, {
    DownloadEpisode? legacyDownload,
    String episodePageUrl = '',
    String source = '',
    String entryKind = HistoryEntryKind.online,
  });

  /// 删除历史记录
  ///
  /// [history] 要删除的历史记录
  Future<void> deleteHistory(History history);

  /// 清空所有历史记录
  Future<void> clearAllHistories();

  /// 获取隐私模式设置
  bool getPrivateMode();
}

/// 历史记录数据访问实现类
///
/// 基于Hive实现的历史记录数据访问层
class HistoryRepository implements IHistoryRepository {
  HistoryRepository({
    Box<History>? historiesBox,
    bool Function()? privateModeReader,
    HistoryProgressSyncAppender? progressSyncAppender,
    HistoryDeleteSyncAppender? deleteSyncAppender,
    HistoryClearSyncAppender? clearSyncAppender,
  })  : _historiesBox = historiesBox ?? GStorage.histories,
        _privateModeReader = privateModeReader ??
            (() => GStorage.getSetting(SettingsKeys.privateMode)),
        _progressSyncAppender = progressSyncAppender ?? _appendProgressSync,
        _deleteSyncAppender = deleteSyncAppender ?? _appendDeleteSync,
        _clearSyncAppender = clearSyncAppender ?? _appendClearSync;

  final Box<History> _historiesBox;
  final bool Function() _privateModeReader;
  final HistoryProgressSyncAppender _progressSyncAppender;
  final HistoryDeleteSyncAppender _deleteSyncAppender;
  final HistoryClearSyncAppender _clearSyncAppender;
  final HistoryStorageCoordinator _storageCoordinator =
      HistoryStorageCoordinator();

  static Future<void> _appendProgressSync({
    required History history,
    required int episode,
    required int road,
    required int progressMs,
    required int updatedAt,
  }) async {
    final historySyncService = HistorySyncService();
    await historySyncService.appendSafely(
      () => historySyncService.appendUpsertProgress(
        history: history,
        episode: episode,
        road: road,
        progressMs: progressMs,
        updatedAt: updatedAt,
      ),
    );
  }

  // Persist deletions before changing Hive, even while synchronization is off.
  // A stale peer can otherwise restore the missing row on the next sync.
  static Future<void> _appendDeleteSync(History history) =>
      HistorySyncService().appendDeleteHistory(history);

  static Future<void> _appendClearSync() => HistorySyncService().appendClearAll();

  @override
  Stream<void> get changes => _historiesBox.watch();

  @override
  List<History> getAllHistories() {
    try {
      final byKey = <String, History>{};
      for (final history in _historiesBox.values) {
        history.entryKind = HistoryEntryKind.normalize(history.entryKind);
        final existing = byKey[history.key];
        if (existing == null ||
            existing.lastWatchTime.isBefore(history.lastWatchTime)) {
          byKey[history.key] = history;
        }
      }
      var histories = byKey.values.toList();
      histories.sort(
        (a, b) =>
            b.lastWatchTime.millisecondsSinceEpoch -
            a.lastWatchTime.millisecondsSinceEpoch,
      );
      return histories;
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get all histories failed',
        error: e,
        stackTrace: stackTrace,
      );
      return [];
    }
  }

  @override
  History? getHistory(
    String adapterName,
    BangumiItem bangumiItem, {
    String source = '',
    String entryKind = HistoryEntryKind.online,
  }) {
    try {
      return _findHistory(adapterName, bangumiItem, entryKind, source: source);
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get history failed. bangumi=${bangumiItem.name}',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Future<void> updateHistory({
    required PlaybackHistoryIdentity identity,
    required Duration progress,
    Duration duration = Duration.zero,
  }) async {
    // 距结尾过近视为已看完，归零保存
    if (duration > Duration.zero &&
        progress >= duration - nearEndWatchedThreshold) {
      progress = Duration.zero;
    }
    await _storageCoordinator.run(() async {
      try {
        if (!identity.canRecord) {
          return;
        }
        // 检查隐私模式
        if (getPrivateMode()) {
          return;
        }

        final episode = identity.episodeNumber;
        final adapterName = identity.pluginName;
        final bangumiItem = identity.bangumiItem;

        final now = DateTime.now();
        final nowMs = now.millisecondsSinceEpoch;
        // 获取或创建历史记录
        var history = _findHistory(
              adapterName,
              bangumiItem,
              identity.entryKind,
              source: identity.source,
            ) ??
            History(
              bangumiItem,
              episode,
              adapterName,
              now,
              identity.source,
              identity.episodeTitle,
              identityVersion: History.sourceIdentity,
              entryKind: identity.entryKind,
              episodePageUrl: identity.episodePageUrl,
            );

        // 更新历史记录
        history.lastWatchEpisode = episode;
        history.lastWatchTime = now;
        history.entryKind = HistoryEntryKind.normalize(identity.entryKind);
        if (identity.source.isNotEmpty) {
          history.lastSrc = identity.source;
        }
        if (identity.episodeTitle.isNotEmpty) {
          history.lastWatchEpisodeName = identity.episodeTitle;
        }
        if (identity.entryKind == HistoryEntryKind.offline ||
            identity.episodePageUrl.isNotEmpty) {
          history.episodePageUrl = identity.episodePageUrl;
        }

        // 更新观看进度
        if (identity.sourceTitle.isNotEmpty) {
          history.sourceTitle = identity.sourceTitle;
        }
        final slot = history.progressKey(episode, identity.episodePageUrl);
        var prog = history.progresses[slot];
        if (prog == null) {
          history.progresses[slot] = Progress(
            episode,
            identity.road,
            progress.inMilliseconds,
            updatedAtMs: nowMs,
          );
        } else {
          prog.episode = episode;
          prog.road = identity.road;
          prog.progress = progress;
          prog.updatedAtMs = nowMs;
        }

        // 保存到存储
        await _historiesBox.put(history.key, history);
        await _progressSyncAppender(
          history: history,
          episode: episode,
          road: identity.road,
          progressMs: progress.inMilliseconds,
          updatedAt: nowMs,
        );
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: update history failed. bangumi=${identity.bangumiItem.name}, episode=${identity.episodeNumber}',
          error: e,
          stackTrace: stackTrace,
        );
      }
    });
  }

  @override
  Progress? getLastWatchingProgress(
    BangumiItem bangumiItem,
    String adapterName, {
    String source = '',
    String entryKind = HistoryEntryKind.online,
  }) {
    try {
      return _findHistory(
        adapterName,
        bangumiItem,
        entryKind,
        source: source,
      )?.lastProgress;
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get last watching progress failed. bangumi=${bangumiItem.name}',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Progress? findProgress(
    BangumiItem bangumiItem,
    String adapterName,
    int episode, {
    DownloadEpisode? legacyDownload,
    String episodePageUrl = '',
    String source = '',
    String entryKind = HistoryEntryKind.online,
  }) {
    try {
      final history = _findHistory(
        adapterName,
        bangumiItem,
        entryKind,
        source: source,
      );
      final progress =
          history?.progresses[history.progressKey(episode, episodePageUrl)];
      if (progress != null ||
          entryKind != HistoryEntryKind.offline ||
          source.isNotEmpty ||
          legacyDownload == null ||
          legacyDownload.episodeNumber != episode) {
        return progress;
      }
      final archive = _historiesBox.get(
        History.scopedKey(
          adapterName,
          bangumiItem,
          entryKind,
          source: '',
          identityVersion: History.archivedIdentity,
        ),
      );
      return archive == null
          ? null
          : archivedOfflineProgress(archive, legacyDownload);
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: find progress failed. bangumi=${bangumiItem.name}, episode=$episode',
        error: e,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  @override
  Future<void> deleteHistory(History history) async {
    await _storageCoordinator.run(() async {
      try {
        await _deleteSyncAppender(history);
        await _historiesBox.delete(history.key);
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: delete history failed. bangumi=${history.bangumiItem.name}',
          error: e,
          stackTrace: stackTrace,
        );
        rethrow;
      }
    });
  }

  @override
  Future<void> clearAllHistories() async {
    await _storageCoordinator.run(() async {
      try {
        await _clearSyncAppender();
        await _historiesBox.clear();
      } catch (e, stackTrace) {
        KazumiLogger().e(
          'GStorage: clear all histories failed',
          error: e,
          stackTrace: stackTrace,
        );
        rethrow;
      }
    });
  }

  @override
  bool getPrivateMode() {
    try {
      return _privateModeReader();
    } catch (e, stackTrace) {
      KazumiLogger().e(
        'GStorage: get private mode setting failed, using default false',
        error: e,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  History? _findHistory(
    String adapterName,
    BangumiItem bangumiItem,
    String entryKind, {
    String source = '',
  }) {
    return _historiesBox.get(
      History.scopedKey(
        adapterName,
        bangumiItem,
        HistoryEntryKind.normalize(entryKind),
        source: source,
        identityVersion: History.sourceIdentity,
      ),
    );
  }
}
