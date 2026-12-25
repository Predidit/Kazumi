import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/floating_toolbar.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/bean/widget/wavy_progress_indicator.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/download/download_widgets.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/utils/format.dart';

class DownloadDetailPage extends StatefulWidget {
  const DownloadDetailPage({
    super.key,
    required this.recordKey,
    required this.controller,
    this.embedded = false,
  });

  final String recordKey;
  final DownloadController controller;

  final bool embedded;

  @override
  State<DownloadDetailPage> createState() => _DownloadDetailPageState();
}

class _DownloadDetailPageState extends State<DownloadDetailPage> {
  final _titleVisible = ValueNotifier(false);
  final Set<int> _selected = {};
  bool _selecting = false;
  bool _deleting = false;

  /// Outlives the stored record while this page closes after a deletion.
  late DownloadRecord _record;

  DownloadController get _controller => widget.controller;

  @override
  void dispose() {
    _titleVisible.dispose();
    super.dispose();
  }

  void _leaveSelection() => setState(() {
        _selecting = false;
        _selected.clear();
      });

  void _toggleSelection(int episodeNumber) => setState(() {
        if (!_selected.remove(episodeNumber)) _selected.add(episodeNumber);
      });

  void _play(DownloadEpisode episode) {
    final record = _record;
    if (_controller.getLocalVideoPath(
            record.bangumiId, record.pluginName, episode.episodeNumber) ==
        null) {
      KazumiDialog.showToast(message: '本地文件不存在');
      return;
    }
    context.pushNamed(
      '/video/',
      arguments: OfflineVideoPlaybackArgs(
        bangumiItem: BangumiItem(
          id: record.bangumiId,
          type: 2,
          name: record.bangumiName,
          nameCn: record.bangumiName,
          summary: '',
          airDate: '',
          airWeekday: 0,
          rank: 0,
          images: {'large': record.bangumiCover},
          tags: [],
          alias: [],
          ratingScore: 0.0,
          votes: 0,
          votesCount: [],
          info: '',
        ),
        pluginName: record.pluginName,
        episodeNumber: episode.episodeNumber,
        road: episode.road,
        downloadedEpisodes: _controller.getCompletedEpisodes(
            record.bangumiId, record.pluginName),
      ),
    );
  }

  Future<void> _delete(Set<int> episodeNumbers) async {
    final record = _record;
    final whole = episodeNumbers.containsAll(record.episodes.keys);
    final confirmed = await KazumiDialog.show<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: Text(whole ? '删除全部下载？' : '删除 ${episodeNumbers.length} 集？'),
        content: Text('「${record.bangumiName}」的'
            '${whole ? '下载记录和' : ''}视频文件将被移除，无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      if (whole) {
        await _controller.deleteRecord(record.bangumiId, record.pluginName);
      } else {
        for (final episodeNumber in episodeNumbers) {
          await _controller.deleteEpisode(
              record.bangumiId, record.pluginName, episodeNumber);
        }
      }
      if (!mounted) return;
      if (!whole || widget.embedded) {
        _leaveSelection();
      } else if (ModalRoute.of(context)?.isCurrent ?? false) {
        context.pop();
      }
    } catch (e) {
      KazumiLogger().w('DownloadDetailPage: failed to delete', error: e);
      KazumiDialog.showToast(message: '删除失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_selecting,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _leaveSelection();
        },
        child: Observer(builder: (context) {
          _record = _controller.getRecordSnapshot(widget.recordKey) ?? _record;
          final episodes = _record.episodes.values.toList()
            ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
          final unfinished = [
            for (final episode in episodes)
              if (episode.status != DownloadStatus.completed) episode,
          ];
          final completed = [
            for (final episode in episodes)
              if (episode.status == DownloadStatus.completed) episode,
          ];
          return Scaffold(
            appBar: SysAppBar(
              toolbarHeight: 64,
              automaticallyImplyLeading: !widget.embedded,
              title: widget.embedded ? null : _buildCollapsedTitle(),
            ),
            floatingActionButtonLocation:
                FloatingActionButtonLocation.centerFloat,
            floatingActionButton: _selecting ? _buildToolbar() : null,
            body: SafeArea(
              top: false,
              bottom: false,
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  _titleVisible.value = notification.metrics.pixels > 56;
                  return false;
                },
                child: LayoutBuilder(builder: (context, constraints) {
                  final inset = math.max(0.0, constraints.maxWidth - 840) / 2;
                  return CustomScrollView(slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 0, inset,
                          MediaQuery.viewPaddingOf(context).bottom + 80),
                      sliver: SliverMainAxisGroup(slivers: [
                        SliverToBoxAdapter(child: _buildHeader()),
                        _buildSection('未完成', unfinished),
                        _buildSection('已完成', completed),
                      ]),
                    ),
                  ]);
                }),
              ),
            ),
          );
        }),
      );

  Widget _buildCollapsedTitle() => ValueListenableBuilder(
        valueListenable: _titleVisible,
        builder: (context, visible, child) => ExcludeSemantics(
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: const Duration(milliseconds: 150),
            child: child,
          ),
        ),
        child: Text(_record.bangumiName),
      );

  Widget _buildHeader() {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final summary = DownloadSummary(_record.episodes.values);
    final secondary = text.bodyLarge?.copyWith(color: colors.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          Row(
            spacing: 20,
            children: [
              DownloadCover(record: _record, width: 96, radius: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        _record.bangumiName,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: text.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(_record.pluginName, style: secondary),
                    Text(
                      [
                        summary.episodeText,
                        if (summary.completedBytes > 0)
                          formatBytes(summary.completedBytes),
                      ].join(' · '),
                      style: secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
          LayoutBuilder(
            builder: (context, constraints) =>
                _buildActions(summary, fill: constraints.maxWidth < 480),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(DownloadSummary summary, {required bool fill}) {
    final active = summary.isActive;
    final select = _selecting ? null : () => setState(() => _selecting = true);
    final main = summary.isFinished
        ? _buildButton('批量选择', Icons.checklist_rounded, select)
        : _buildButton(
            active ? '暂停下载' : '继续下载',
            active ? Icons.pause_rounded : Icons.play_arrow_rounded,
            () => _controller.toggleRecordDownloads(_record),
            primary: !active,
          );
    return Row(
      spacing: 8,
      children: [
        fill ? Expanded(child: main) : main,
        if (!summary.isFinished)
          MediumIconButton(
            tooltip: '批量选择',
            icon: Icons.checklist_rounded,
            onPressed: select,
          ),
        MediumIconButton(
          tooltip: '删除全部下载',
          icon: Icons.delete_rounded,
          foregroundColor: Theme.of(context).colorScheme.error,
          onPressed: _selecting || _deleting
              ? null
              : () => _delete(_record.episodes.keys.toSet()),
        ),
      ],
    );
  }

  Widget _buildButton(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    bool primary = false,
  }) {
    final build = primary ? FilledButton.icon : FilledButton.tonalIcon;
    return SpringButtonShape(
      style: StateActionButton.styleOf(context, medium: true).copyWith(
        visualDensity: VisualDensity.standard,
        iconSize: const WidgetStatePropertyAll(24),
        textStyle:
            WidgetStatePropertyAll(Theme.of(context).textTheme.titleMedium),
      ),
      builder: (style, states) => build(
        style: style,
        statesController: states,
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
      ),
    );
  }

  Widget _buildSection(String title, List<DownloadEpisode> episodes) =>
      DownloadSection(
        title: title,
        items: episodes,
        itemBuilder: _buildEpisode,
      );

  Widget _buildEpisode(
    DownloadEpisode episode, {
    required bool first,
    required bool last,
  }) {
    final number = episode.episodeNumber;
    final selected = _selected.contains(number);
    final completed = episode.status == DownloadStatus.completed;
    return SplitListRow(
      key: ValueKey(number),
      first: first,
      last: last,
      selected: selected,
      onTap: _selecting
          ? () => _toggleSelection(number)
          : completed
              ? () => _play(episode)
              : null,
      onLongPress: _selecting
          ? null
          : () => setState(() {
                _selecting = true;
                _selected.add(number);
              }),
      child: Semantics(
        selected: _selecting ? selected : null,
        child: Builder(
          builder: (context) => _buildEpisodeContent(context, episode),
        ),
      ),
    );
  }

  Widget _buildEpisodeContent(BuildContext context, DownloadEpisode episode) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final failed = episode.status == DownloadStatus.failed;
    final completed = episode.status == DownloadStatus.completed;
    final variant =
        SplitListRow.contentColorOf(context, colors.onSurfaceVariant);
    final secondary = text.bodyMedium?.copyWith(
      color: failed ? colors.error : variant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final status = _statusOf(episode);
    final action = _selecting ? null : _actionOf(episode);
    final selected = _selected.contains(episode.episodeNumber);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding:
            EdgeInsetsDirectional.fromSTEB(16, 10, action == null ? 16 : 4, 10),
        child: Row(
          children: [
            _selecting
                ? Icon(
                    selected
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: selected ? colors.primary : variant,
                  )
                : Icon(_iconOf(episode.status),
                    color: failed ? colors.error : variant),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    episode.episodeName.isNotEmpty
                        ? episode.episodeName
                        : '第${episode.episodeNumber}集',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyLarge?.copyWith(
                      color: SplitListRow.contentColorOf(
                          context, colors.onSurface),
                    ),
                  ),
                  if (!completed)
                    Text(
                      status,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: secondary,
                    ),
                  if (episode.status == DownloadStatus.downloading)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: LinearWavyProgressIndicator(
                          value: episode.progressPercent),
                    ),
                ],
              ),
            ),
            if (completed) ...[
              const SizedBox(width: 16),
              Text(status, style: secondary),
            ],
            if (action != null) ...[const SizedBox(width: 8), action],
          ],
        ),
      ),
    );
  }

  static IconData _iconOf(int status) => switch (status) {
        DownloadStatus.completed => Icons.play_circle_rounded,
        DownloadStatus.failed => Icons.error_rounded,
        DownloadStatus.resolving ||
        DownloadStatus.pending =>
          Icons.schedule_rounded,
        _ => Icons.download_rounded,
      };

  String _statusOf(DownloadEpisode episode) {
    final percent = '${(episode.progressPercent * 100).round()}%';
    switch (episode.status) {
      case DownloadStatus.completed:
        return episode.totalBytes > 0 ? formatBytes(episode.totalBytes) : '';
      case DownloadStatus.downloading:
        final speed = _controller.getSpeed(
            _record.bangumiId, _record.pluginName, episode.episodeNumber);
        return speed > 0 ? '$percent · ${formatSpeed(speed)}' : percent;
      case DownloadStatus.resolving:
        return '正在解析视频源';
      case DownloadStatus.failed:
        return episode.errorMessage.isEmpty ? '下载失败' : episode.errorMessage;
      case DownloadStatus.paused:
        return episode.progressPercent > 0 ? '已暂停 · $percent' : '已暂停';
      default:
        return '排队中';
    }
  }

  Widget? _actionOf(DownloadEpisode episode) {
    final id = _record.bangumiId;
    final plugin = _record.pluginName;
    final number = episode.episodeNumber;
    void retry() => _controller.retryDownload(
        bangumiId: id, pluginName: plugin, episodeNumber: number);
    void pause() => _controller.pauseDownload(id, plugin, number);
    final (tooltip, icon, onPressed) = switch (episode.status) {
      DownloadStatus.downloading || DownloadStatus.resolving => (
          '暂停',
          Icons.pause_rounded,
          pause
        ),
      DownloadStatus.paused => ('继续', Icons.play_arrow_rounded, retry),
      DownloadStatus.failed => ('重试', Icons.refresh_rounded, retry),
      DownloadStatus.pending => (
          '优先下载',
          Icons.vertical_align_top_rounded,
          () => _controller.priorityDownload(
              bangumiId: id, pluginName: plugin, episodeNumber: number)
        ),
      _ => (null, null, null),
    };
    if (onPressed == null) return null;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }

  Widget _buildToolbar() {
    final numbers = _record.episodes.keys.toSet();
    final selected = _selected.intersection(numbers);
    final all = selected.length == numbers.length;
    return SelectionToolbar(
      label: '已选 ${selected.length} 集',
      allSelected: all,
      onClose: _leaveSelection,
      onToggleAll: () => setState(() {
        _selected.clear();
        if (!all) _selected.addAll(numbers);
      }),
      onDelete: selected.isEmpty || _deleting ? null : () => _delete(selected),
    );
  }
}
