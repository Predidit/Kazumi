import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/info/source_health.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_source/video_speed_probe.dart';

/// A source that can be downloaded from, ranked best (fastest) first.
class DownloadCandidate {
  const DownloadCandidate({
    required this.plugin,
    required this.item,
    required this.tier,
    this.video,
  });

  final Plugin plugin;
  final SearchItem item;
  final SourceTier tier;
  final VideoProbeResult? video;

  String get name => plugin.name;

  String get speedLabel {
    final v = video;
    if (v == null) return '未测速';
    if (v.isRunning) return '测速中';
    if (v.grade == VideoGrade.failed) return '视频失败';
    return formatSpeed(v.bytesPerSecond);
  }
}

enum _Mode { unified, split, custom }

/// 批量下载: pick episodes, then download them all from the fastest source
/// (default), spread them across the fastest few sources in parallel, or
/// choose a source per episode.
class BatchDownloadSheet extends StatefulWidget {
  const BatchDownloadSheet({
    super.key,
    required this.bangumiItem,
    required this.candidates,
    required this.loadRoads,
  });

  final BangumiItem bangumiItem;

  /// Best first; the first one is the default source.
  final List<DownloadCandidate> candidates;

  /// Episode lists per source (cached by the caller).
  final Future<List<Road>> Function(DownloadCandidate source) loadRoads;

  @override
  State<BatchDownloadSheet> createState() => _BatchDownloadSheetState();
}

class _BatchDownloadSheetState extends State<BatchDownloadSheet> {
  final DownloadController _downloads = inject<DownloadController>();

  _Mode _mode = _Mode.unified;
  late String _unified = widget.candidates.first.name;
  int _splitCount = 2;
  late int _parallel =
      GStorage.getSetting<int>(SettingsKeys.downloadParallelEpisodes);

  final Map<String, List<Road>> _roads = {};
  final Map<String, Object> _roadErrors = {};
  final Set<int> _selected = {};
  final Map<int, String> _custom = {};
  bool _starting = false;

  DownloadCandidate _byName(String name) =>
      widget.candidates.firstWhere((c) => c.name == name);

  /// First playlist with episodes; downloads use it for every source.
  Road? _mainRoad(String name) =>
      _roads[name]?.where((r) => r.data.isNotEmpty).firstOrNull;

  int _mainRoadIndex(String name) =>
      _roads[name]?.indexWhere((r) => r.data.isNotEmpty) ?? -1;

  Road? get _reference => _mainRoad(_unified);

  @override
  void initState() {
    super.initState();
    _load(_unified);
  }

  Future<void> _load(String name) async {
    if (_roads.containsKey(name)) return;
    try {
      final roads = await widget.loadRoads(_byName(name));
      if (!mounted) return;
      setState(() {
        _roads[name] = roads;
        _roadErrors.remove(name);
      });
    } catch (e) {
      KazumiLogger().w('BatchDownload: failed to load episodes of $name',
          error: e);
      if (mounted) setState(() => _roadErrors[name] = e);
    }
  }

  List<String> get _splitSources => widget.candidates
      .where((c) => c.tier.isPlayable)
      .take(_splitCount)
      .map((c) => c.name)
      .toList();

  /// Source chosen for each selected episode under the current mode.
  Map<int, String> _assignment() {
    final episodes = _selected.toList()..sort();
    switch (_mode) {
      case _Mode.unified:
        return {for (final e in episodes) e: _unified};
      case _Mode.split:
        final sources = _splitSources;
        if (sources.isEmpty) return {for (final e in episodes) e: _unified};
        return {
          for (final (i, e) in episodes.indexed) e: sources[i % sources.length],
        };
      case _Mode.custom:
        return {for (final e in episodes) e: _custom[e] ?? _unified};
    }
  }

  String _episodeLabel(int episode) {
    final road = _reference;
    if (road == null) return '第 $episode 集';
    final ids = road.identifier;
    final name = episode - 1 < ids.length ? ids[episode - 1].trim() : '';
    return name.isEmpty ? '第 $episode 集' : name;
  }

  Future<void> _start() async {
    final plan = _assignment();
    if (plan.isEmpty) return;
    setState(() => _starting = true);
    // Make sure every source involved has its episode list.
    await Future.wait(plan.values.toSet().map(_load));
    if (!mounted) return;
    await GStorage.putSetting<int>(
        SettingsKeys.downloadParallelEpisodes, _parallel);

    final item = widget.bangumiItem;
    var queued = 0;
    final fellBack = <int>[];
    final perSource = <String, int>{};
    for (final entry in plan.entries) {
      var source = entry.value;
      final episode = entry.key;
      var road = _mainRoad(source);
      // A source without this episode falls back to the default source.
      if (road == null || episode > road.data.length) {
        source = _unified;
        road = _mainRoad(source);
        fellBack.add(episode);
      }
      if (road == null || episode > road.data.length) continue;
      await _downloads.startDownload(
        bangumiId: item.id,
        bangumiName: item.nameCn.isNotEmpty ? item.nameCn : item.name,
        bangumiCover: item.images['large'] ?? '',
        pluginName: source,
        episodeNumber: episode,
        episodeName: road.identifier.length >= episode
            ? road.identifier[episode - 1]
            : '第 $episode 集',
        road: _mainRoadIndex(source),
        episodePageUrl: road.data[episode - 1],
      );
      queued++;
      perSource[source] = (perSource[source] ?? 0) + 1;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    final split = perSource.entries.map((e) => '${e.key} ${e.value} 集').join('、');
    KazumiDialog.showToast(
      message: '已加入下载 $queued 集（$split）'
          '${fellBack.isEmpty ? '' : '，${fellBack.length} 集改用 $_unified'}',
      showActionButton: true,
      actionLabel: '下载管理',
      onActionPressed: () {
        final navigation = rootNavigatorKey.currentContext;
        if (navigation != null && navigation.mounted) {
          navigation.pushNamed('/settings/download/');
        }
      },
      duration: const Duration(seconds: 5),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reference = _reference;
    final count = reference?.data.length ?? 0;
    final plan = _assignment();
    final splitSources = _splitSources;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MaterialBottomSheetHeader(
            title: '批量下载',
            description: count == 0
                ? '正在读取剧集…'
                : '${widget.candidates.length} 个可用来源 · 以 $_unified 的剧集为准 · 共 $count 集',
            compact: true,
            onClose: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              children: [
                SegmentedButton<_Mode>(
                  segments: const [
                    ButtonSegment(
                      value: _Mode.unified,
                      icon: Icon(Icons.bolt_rounded),
                      label: Text('最快来源'),
                    ),
                    ButtonSegment(
                      value: _Mode.split,
                      icon: Icon(Icons.call_split_rounded),
                      label: Text('多来源同时'),
                    ),
                    ButtonSegment(
                      value: _Mode.custom,
                      icon: Icon(Icons.tune_rounded),
                      label: Text('自定义'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (value) {
                    setState(() => _mode = value.first);
                    if (_mode == _Mode.split) splitSources.forEach(_load);
                  },
                ),
                const SizedBox(height: 12),
                ..._modeControls(theme, splitSources),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text('选择集数', style: theme.textTheme.titleSmall),
                    const Spacer(),
                    TextButton(
                      onPressed: count == 0
                          ? null
                          : () => setState(() {
                                _selected
                                  ..clear()
                                  ..addAll([for (var i = 1; i <= count; i++) i]);
                              }),
                      child: const Text('全选'),
                    ),
                    TextButton(
                      onPressed: _selected.isEmpty
                          ? null
                          : () => setState(_selected.clear),
                      child: const Text('清除'),
                    ),
                  ],
                ),
                if (reference == null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: _roadErrors.containsKey(_unified)
                          ? Text('读取 $_unified 的剧集失败，请换一个来源',
                              style: TextStyle(color: colors.error))
                          : const CircularProgressIndicator(),
                    ),
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var e = 1; e <= count; e++)
                        _episodeChip(e, plan[e], theme),
                    ],
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Icon(Icons.video_library_rounded,
                        size: 18, color: colors.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Text('同时下载 $_parallel 集',
                        style: theme.textTheme.bodyMedium),
                    Expanded(
                      child: Slider(
                        value: _parallel.toDouble(),
                        min: 1,
                        max: 5,
                        divisions: 4,
                        label: '$_parallel',
                        onChanged: (v) => setState(() => _parallel = v.round()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: FilledButton.icon(
                onPressed: _selected.isEmpty || _starting ? null : _start,
                icon: _starting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded),
                label: Text(_selected.isEmpty
                    ? '先选择要下载的集数'
                    : '下载 ${_selected.length} 集'
                        '${plan.values.toSet().length > 1 ? '（${plan.values.toSet().length} 个来源同时）' : '（$_unified）'}'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _modeControls(ThemeData theme, List<String> splitSources) {
    final colors = theme.colorScheme;
    final hint = theme.textTheme.bodySmall
        ?.copyWith(color: colors.onSurfaceVariant);
    switch (_mode) {
      case _Mode.unified:
        return [
          DropdownButtonFormField<String>(
            initialValue: _unified,
            decoration: const InputDecoration(
              labelText: '下载来源',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final (i, c) in widget.candidates.indexed)
                DropdownMenuItem(
                  value: c.name,
                  child: Text(
                      '${c.name} · ${c.speedLabel}${i == 0 ? '（最快）' : ''}'),
                ),
            ],
            onChanged: (name) {
              if (name == null) return;
              setState(() => _unified = name);
              _load(name);
            },
          ),
          const SizedBox(height: 6),
          Text('所有选中的集数都从这个来源下载。默认是视频下载速度最快的来源。', style: hint),
        ];
      case _Mode.split:
        final playable =
            widget.candidates.where((c) => c.tier.isPlayable).length;
        return [
          Row(
            children: [
              Text('分给最快的 $_splitCount 个来源',
                  style: theme.textTheme.bodyMedium),
              Expanded(
                child: Slider(
                  value: _splitCount.toDouble(),
                  min: 2,
                  max: playable.clamp(2, 5).toDouble(),
                  divisions: (playable.clamp(2, 5) - 2).clamp(1, 3),
                  label: '$_splitCount',
                  onChanged: playable < 3
                      ? null
                      : (v) {
                          setState(() => _splitCount = v.round());
                          _splitSources.forEach(_load);
                        },
                ),
              ),
            ],
          ),
          Text(
            '轮流分配：${splitSources.join('、')}。不同来源同时下载不同集；'
            '某来源缺少某集时改用 $_unified。',
            style: hint,
          ),
        ];
      case _Mode.custom:
        return [
          Text('点集数选择或取消；长按（或右键）一集可指定它的来源，未指定的用 $_unified。',
              style: hint),
        ];
    }
  }

  Widget _episodeChip(int episode, String? source, ThemeData theme) {
    final selected = _selected.contains(episode);
    final showSource = selected && _mode != _Mode.unified && source != null;
    final chip = FilterChip(
      selected: selected,
      showCheckmark: false,
      label: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_episodeLabel(episode)),
          if (showSource)
            Text(
              source,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
        ],
      ),
      onSelected: (on) => setState(() {
        if (on) {
          _selected.add(episode);
        } else {
          _selected.remove(episode);
        }
      }),
    );
    if (_mode != _Mode.custom) return chip;
    return GestureDetector(
      onLongPress: () => _pickSource(episode),
      onSecondaryTap: () => _pickSource(episode),
      child: chip,
    );
  }

  Future<void> _pickSource(int episode) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text('${_episodeLabel(episode)} 从哪个来源下载')),
            for (final c in widget.candidates)
              ListTile(
                leading: SourceStatusDot(tier: c.tier),
                title: Text(c.name),
                trailing: Text(c.speedLabel),
                selected: (_custom[episode] ?? _unified) == c.name,
                onTap: () => Navigator.of(context).pop(c.name),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _custom[episode] = picked;
      _selected.add(episode);
    });
    _load(picked);
  }
}
