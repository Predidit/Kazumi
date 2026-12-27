import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:kazumi/bean/widget/play_pause_icon.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/bean/widget/wavy_progress_indicator.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/utils/format.dart';

class DownloadSummary {
  DownloadSummary(Iterable<DownloadEpisode> episodes)
      : _episodes = episodes.toList();

  final List<DownloadEpisode> _episodes;

  int _count(int status) =>
      _episodes.where((episode) => episode.status == status).length;

  int get total => _episodes.length;
  int get completed => _count(DownloadStatus.completed);
  int get downloading => _count(DownloadStatus.downloading);
  int get resolving => _count(DownloadStatus.resolving);
  int get pending => _count(DownloadStatus.pending);
  int get failed => _count(DownloadStatus.failed);

  bool get isFinished => completed == total;
  bool get isActive =>
      _episodes.any((episode) => DownloadStatus.isActive(episode.status));

  int get completedBytes => _episodes.fold(
      0,
      (sum, episode) => episode.status == DownloadStatus.completed
          ? sum + episode.totalBytes
          : sum);

  double get progress =>
      _episodes.fold(
          0.0,
          (sum, episode) => episode.status == DownloadStatus.completed
              ? sum + 1
              : sum + episode.progressPercent) /
      math.max(total, 1);

  String get episodeText => isFinished ? '$total 集' : '$completed / $total 集';

  String get statusText {
    if (isFinished) {
      return completedBytes == 0 ? '' : formatBytes(completedBytes);
    }
    if (resolving > 0) return '正在解析视频源';
    if (pending > 0) return '排队中';
    return failed > 0 ? '$failed 集下载失败' : '已暂停';
  }
}

class DownloadSection<T> extends StatelessWidget {
  const DownloadSection({
    super.key,
    this.title,
    required this.items,
    required this.itemBuilder,
  });

  final String? title;
  final List<T> items;
  final Widget Function(T item, {required bool first, required bool last})
      itemBuilder;

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
        slivers: [
          if (items.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: title == null
                  ? const SizedBox(height: 8)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(32, 0, 32, 8),
                      child: SectionHeader(title: Text(title!)),
                    ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: splitListRowGap),
                itemBuilder: (context, index) => itemBuilder(
                  items[index],
                  first: index == 0,
                  last: index == items.length - 1,
                ),
              ),
            ),
          ],
        ],
      );
}

class DownloadCover extends StatelessWidget {
  const DownloadCover({
    super.key,
    required this.record,
    required this.width,
    required this.radius,
  });

  final DownloadRecord record;
  final double width;
  final double radius;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: NetworkImgLayer(
          src: record.bangumiCover,
          width: width,
          height: width * 4 / 3,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

class DownloadRecordTile extends StatelessWidget {
  const DownloadRecordTile({
    super.key,
    required this.record,
    required this.first,
    required this.last,
    required this.selected,
    required this.onTap,
    required this.onToggle,
  });

  final DownloadRecord record;
  final bool first;
  final bool last;
  final bool selected;
  final VoidCallback onTap;

  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => SplitListRow(
        first: first,
        last: last,
        selected: selected,
        onTap: onTap,
        child: Semantics(
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Builder(builder: _buildContent),
          ),
        ),
      );

  Widget _buildContent(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final summary = DownloadSummary(record.episodes.values);
    final failed = !summary.isActive && summary.failed > 0;
    final secondary = text.bodyMedium?.copyWith(
      color: SplitListRow.contentColorOf(context, colors.onSurfaceVariant),
    );
    return Row(
      children: [
        DownloadCover(record: record, width: 56, radius: 8),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                record.bangumiName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: SplitListRow.contentColorOf(context, colors.onSurface),
                ),
              ),
              Text(
                '${summary.episodeText} · ${record.pluginName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: secondary,
              ),
              if (summary.downloading > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: LinearWavyProgressIndicator(
                    value: summary.progress,
                    trackColor: selected ? colors.surface : null,
                    semanticsLabel: '下载进度',
                  ),
                )
              else if (summary.statusText.isNotEmpty)
                Text(
                  summary.statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: failed
                      ? secondary?.copyWith(color: colors.error)
                      : secondary,
                ),
            ],
          ),
        ),
        if (!summary.isFinished) ...[
          const SizedBox(width: 12),
          _ToggleButton(
            active: summary.isActive,
            activeColor:
                selected ? colors.surface : colors.surfaceContainerHighest,
            onPressed: onToggle,
          ),
        ],
      ],
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({
    required this.active,
    required this.activeColor,
    required this.onPressed,
  });

  final bool active;
  final Color activeColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SpringBuilder(
      value: active ? 1 : 0,
      spring: ExpressiveMotion.fastSpatial,
      builder: (context, square, _) => SpringButtonShape(
        style: IconButton.styleFrom(
          fixedSize: const Size.square(48),
          visualDensity: VisualDensity.standard,
          backgroundColor: active ? activeColor : colors.primaryContainer,
          foregroundColor:
              active ? colors.onSurfaceVariant : colors.onPrimaryContainer,
        ).copyWith(
          shape: WidgetStateProperty.resolveWith(
            (states) => RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(
                states.contains(WidgetState.pressed)
                    ? 8
                    : lerpDouble(24, 16, square)!,
              ),
            ),
          ),
        ),
        builder: (style, states) => IconButton.filledTonal(
          tooltip: active ? '暂停下载' : '继续下载',
          style: style,
          statesController: states,
          onPressed: onPressed,
          icon: PlayPauseIcon(playing: active, iconSize: 24),
        ),
      ),
    );
  }
}
