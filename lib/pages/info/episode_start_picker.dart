import 'package:flutter/material.dart';

import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/video/episode_selection_panel.dart';

/// Where playback should start, chosen before opening the player.
typedef EpisodeStart = ({int episode, int road, int? offsetSeconds});

/// Asks which playlist (road) and episode to play before the player
/// opens; pops an [EpisodeStart], or nothing when closed.
class EpisodeStartPicker extends StatelessWidget {
  const EpisodeStartPicker({
    super.key,
    required this.bangumiItem,
    required this.pluginName,
    required this.title,
    required this.roads,
    required this.historyController,
  });

  final BangumiItem bangumiItem;
  final String pluginName;
  final String title;
  final List<Road> roads;
  final HistoryController historyController;

  bool _exists(int episode, int road) =>
      road >= 0 &&
      road < roads.length &&
      episode >= 1 &&
      episode <= roads[road].data.length;

  /// Last position for this bangumi: this source first, otherwise the most
  /// recent other source (same episode number, offset kept).
  ({EpisodeStart start, String label, String? fromSource})? _resume() {
    final own = historyController.lastWatching(bangumiItem, pluginName);
    if (own != null && _exists(own.episode, own.road)) {
      return (
        start: (
          episode: own.episode,
          road: own.road,
          offsetSeconds: own.progress.inSeconds,
        ),
        label: _label(own.episode, own.road, own.progress),
        fromSource: null,
      );
    }
    History? latest;
    for (final h in historyController.histories) {
      if (h.bangumiItem.id != bangumiItem.id ||
          h.entryKind != HistoryEntryKind.online ||
          h.adapterName == pluginName) {
        continue;
      }
      if (latest == null || h.lastWatchTime.isAfter(latest.lastWatchTime)) {
        latest = h;
      }
    }
    if (latest == null) return null;
    final episode = latest.lastWatchEpisode;
    final progress = latest.progresses[episode];
    // Other sources number their playlists differently; keep the episode.
    final road = progress != null && _exists(episode, progress.road)
        ? progress.road
        : 0;
    if (!_exists(episode, road)) return null;
    return (
      start: (
        episode: episode,
        road: road,
        offsetSeconds: progress?.progress.inSeconds,
      ),
      label: _label(episode, road, progress?.progress),
      fromSource: latest.adapterName,
    );
  }

  String _episodeName(int episode, int road) {
    final ids = roads[road].identifier;
    final name = episode - 1 < ids.length ? ids[episode - 1].trim() : '';
    return name.isEmpty ? '第 $episode 集' : name;
  }

  String _label(int episode, int road, Duration? at) {
    final parts = <String>[
      _episodeName(episode, road),
      if (roads.length > 1) _roadName(road),
      if (at != null && at > Duration.zero) '看到 ${_clock(at)}',
    ];
    return parts.join(' · ');
  }

  String _roadName(int road) {
    final name = roads[road].name.trim();
    return name.isEmpty ? '播放列表 ${road + 1}' : name;
  }

  static String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resume = _resume();
    final lastIndex = roads.isEmpty ? 0 : roads[0].data.length;
    final totalEpisodes =
        roads.fold<int>(0, (sum, road) => sum + road.data.length);

    void pick(EpisodeStart start) => Navigator.of(context).pop(start);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MaterialBottomSheetHeader(
            title: '选择要播放的集数',
            description: roads.length > 1
                ? '$pluginName · ${roads.length} 个播放列表 · 共 $totalEpisodes 集'
                : '$pluginName · 共 $lastIndex 集',
            compact: true,
            onClose: () => Navigator.of(context).pop(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (resume != null)
                  FilledButton.icon(
                    onPressed: () => pick(resume.start),
                    icon: const Icon(Icons.history_rounded, size: 18),
                    label: Text(
                      resume.fromSource == null
                          ? '继续观看：${resume.label}'
                          : '接着 ${resume.fromSource} 的进度：${resume.label}',
                    ),
                  ),
                if (lastIndex > 0)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        pick((episode: 1, road: 0, offsetSeconds: 0)),
                    icon: const Icon(Icons.first_page_rounded, size: 18),
                    label: const Text('从第 1 集开始'),
                  ),
                if (lastIndex > 1)
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        pick((episode: lastIndex, road: 0, offsetSeconds: null)),
                    icon: const Icon(Icons.fiber_new_rounded, size: 18),
                    label: Text('最新：${_episodeName(lastIndex, 0)}'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
            child: Text(
              '或在下面选择播放列表和集数',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: EpisodeSelectionPanel(
              title: title,
              roads: roads,
              selectedRoad: resume?.start.road ?? 0,
              selectedEpisode: resume?.start.episode ?? 1,
              downloads: const {},
              // Offset null: the player resumes this episode's own history
              // when "自动跳转" is on.
              onEpisodeSelected: (episode, road) =>
                  pick((episode: episode, road: road, offsetSeconds: null)),
            ),
          ),
        ],
      ),
    );
  }
}
