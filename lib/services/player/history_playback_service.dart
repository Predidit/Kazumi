import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/utils/episode_url.dart';

LegacyOfflineSlot? legacyOfflineSlot(DownloadEpisode? download) {
  if (download == null ||
      download.storageId != null ||
      download.status != DownloadStatus.completed) {
    return null;
  }
  return (
    episode: download.episodeNumber,
    road: download.road,
    completedAt: download.completedAt,
  );
}

sealed class HistoryPlaybackResult {
  const HistoryPlaybackResult();
}

class HistoryPlaybackReady extends HistoryPlaybackResult {
  const HistoryPlaybackReady(this.args);

  final VideoPlaybackArgs args;
}

class HistoryPlaybackUnavailable extends HistoryPlaybackResult {
  const HistoryPlaybackUnavailable(this.reason);

  final String reason;
}

/// Restores a history entry into arguments the player route can take.
///
/// The history page and the my page share this one resolution path; cards
/// carry no source-lookup logic of their own.
class HistoryPlaybackService {
  HistoryPlaybackService(this._pluginsController, this._downloadController);

  final PluginsController _pluginsController;
  final DownloadController _downloadController;

  /// [cancelToken] lets the caller abort the online lookup, e.g. when the
  /// loading dialog it put up is dismissed.
  Future<HistoryPlaybackResult> open(
    History history, {
    RuleCancelToken? cancelToken,
  }) async {
    if (!history.usesPages && history.entryKind == HistoryEntryKind.online) {
      return const HistoryPlaybackUnavailable('旧历史缺少剧集标识，请从番剧详情重新选集');
    }
    if (HistoryEntryKind.normalize(history.entryKind) ==
        HistoryEntryKind.offline) {
      final args = _offlineArgs(history);
      if (args != null) return HistoryPlaybackReady(args);
      if (history.identityVersion == History.archivedIdentity) {
        return const HistoryPlaybackUnavailable('旧历史无法匹配本地缓存，请从下载管理重新选集');
      }
      return const HistoryPlaybackUnavailable('未找到可用缓存');
    }

    final args = await _onlineArgs(history, cancelToken);
    return args == null
        ? const HistoryPlaybackUnavailable('在线源不可用，请重新选择播放源')
        : HistoryPlaybackReady(args);
  }

  Future<VideoPlaybackArgs?> _onlineArgs(
    History history,
    RuleCancelToken? cancelToken,
  ) async {
    if (history.lastSrc.isEmpty) {
      return null;
    }
    Plugin? targetPlugin;
    for (final plugin in _pluginsController.pluginList) {
      if (plugin.name == history.adapterName) {
        targetPlugin = plugin;
        break;
      }
    }
    if (targetPlugin == null) {
      return null;
    }
    final resumeFrom = history.resumeTarget;
    try {
      final source = _chapterSource(targetPlugin, history);
      final roads = await targetPlugin.queryChapterRoads(
        source,
        cancelToken: cancelToken,
      );
      if (roads.isEmpty) {
        return null;
      }
      return OnlineVideoPlaybackArgs(
        bangumiItem: history.bangumiItem,
        plugin: targetPlugin,
        title: history.displayTitle,
        src: source,
        roads: roads,
        resumeFrom: resumeFrom,
      );
    } catch (_) {
      KazumiLogger().w("QueryManager: failed to query roads");
      return null;
    }
  }

  // Only rebase an absolute XPath link belonging to the old episode site.
  // Relative links already use the rule base. API IDs are opaque.
  String _chapterSource(Plugin plugin, History history) {
    final source = history.lastSrc;
    final old = Uri.tryParse(source);
    if (old == null ||
        old.host.isEmpty ||
        (old.hasScheme && old.scheme != 'http' && old.scheme != 'https') ||
        old.host != Uri.tryParse(history.episodePageUrl)?.host ||
        plugin.chapterMode != RuleMode.xpath) {
      return source;
    }
    final base = Uri.tryParse(plugin.baseUrl);
    if (base == null ||
        base.host.isEmpty ||
        (base.scheme != 'http' && base.scheme != 'https')) {
      return source;
    }
    return Uri(
      scheme: base.scheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: old.path,
      query: old.hasQuery ? old.query : null,
      fragment: old.hasFragment ? old.fragment : null,
    ).toString();
  }

  VideoPlaybackArgs? _offlineArgs(History history) {
    final candidates = _downloadController.records.where(
      (record) =>
          record.bangumiId == history.bangumiItem.id &&
          record.pluginName == history.adapterName &&
          (DownloadRecord.isSourceKey(history.lastSrc)
              ? record.key == history.lastSrc
              : record.sourceId == null),
    );
    final pageKey = episodeUrlKey(history.episodePageUrl);
    for (final record in candidates) {
      for (final episode in record.completedEpisodes) {
        final matches = history.episodePageUrl.isNotEmpty
            ? episode.episodePageUrl.isNotEmpty &&
                  episodeUrlKey(episode.episodePageUrl) == pageKey
            : record.sourceId == null &&
                  episode.episodeNumber == history.lastWatchEpisode;
        if (!matches) continue;
        if (history.identityVersion == History.archivedIdentity &&
            history.archivedOfflineProgress(legacyOfflineSlot(episode)) == null) {
          continue;
        }
        if (_downloadController.getLocalVideoPath(episode) == null) {
          continue;
        }

        return OfflineVideoPlaybackArgs(
          bangumiItem: history.bangumiItem,
          pluginName: record.pluginName,
          episodeNumber: episode.episodeNumber,
          episodeId: episode.id,
          recordKey: record.key,
          sourceTitle: record.displayName,
          road: episode.road,
          downloadedEpisodes: record.completedEpisodes,
        );
      }
    }
    return null;
  }
}
