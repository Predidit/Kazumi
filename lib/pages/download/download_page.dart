import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/play_pause_icon.dart';
import 'package:kazumi/bean/widget/two_pane_layout.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/download/download_detail_page.dart';
import 'package:kazumi/pages/download/download_widgets.dart';
import 'package:kazumi/utils/format.dart';

class DownloadPage extends StatefulWidget {
  const DownloadPage({
    super.key,
    required this.controller,
  });

  final DownloadController controller;

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  DownloadController get _controller => widget.controller;

  /// Kept while the lists reorder, so the detail pane does not switch records.
  String? _detailKey;

  @override
  void initState() {
    super.initState();
    _controller.refreshRecords();
  }

  Future<void> _resumeAll(List<DownloadRecord> records) async {
    for (final record in records) {
      await _controller.resumeAllDownloads(record.bangumiId, record.pluginName);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) => Observer(builder: (context) {
              final records = _controller.records.toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
              final unfinished = [
                for (final record in records)
                  if (!DownloadSummary(record.episodes.values).isFinished)
                    record,
              ];
              final finished = [
                for (final record in records)
                  if (!unfinished.contains(record)) record,
              ];
              if (records.isEmpty || !TwoPaneLayout.fits(constraints)) {
                return _buildList(unfinished, finished);
              }
              if (!records.any((record) => record.key == _detailKey)) {
                _detailKey = [...unfinished, ...finished].first.key;
              }
              return TwoPaneLayout(
                leading: _buildList(unfinished, finished, current: _detailKey),
                detail: DownloadDetailPage(
                  key: ValueKey(_detailKey),
                  recordKey: _detailKey!,
                  controller: _controller,
                  embedded: true,
                ),
              );
            }),
          ),
        ),
      );

  Widget _buildList(
    List<DownloadRecord> unfinished,
    List<DownloadRecord> finished, {
    String? current,
  }) {
    final records = [...unfinished, ...finished];
    final summary = DownloadSummary(
      records.expand((record) => record.episodes.values),
    );
    final showToggleAll = unfinished.length > 1;
    return Scaffold(
      floatingActionButton: showToggleAll
          ? FloatingActionButton.extended(
              onPressed: summary.isActive
                  ? _controller.pauseAllDownloads
                  : () => _resumeAll(unfinished),
              icon: PlayPauseIcon(playing: summary.isActive, iconSize: 24),
              label: Text(summary.isActive ? '全部暂停' : '全部继续'),
            )
          : null,
      body: CustomScrollView(
        slivers: [
          SettingsLargeAppBar(
            title: '下载管理',
            subtitle: records.isEmpty ? null : _subtitle(records, summary),
            showWindowButton: current == null,
            actions: [
              IconButton(
                tooltip: '下载设置',
                onPressed: () =>
                    context.pushNamed('/settings/download-settings'),
                icon: const Icon(Icons.settings_rounded),
              ),
            ],
          ),
          if (records.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: GeneralEmptyState(
                icon: Icons.download_rounded,
                title: '还没有下载记录',
              ),
            ),
          _buildSection(null, unfinished, current),
          _buildSection(unfinished.isEmpty ? null : '已完成', finished, current),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom +
                  (showToggleAll ? 80 : 8),
            ),
          ),
        ],
      ),
    );
  }

  String _subtitle(List<DownloadRecord> records, DownloadSummary summary) {
    if (summary.downloading > 0) {
      var speed = 0.0;
      for (final record in records) {
        for (final episode in record.episodes.values) {
          speed += _controller.getSpeed(
              record.bangumiId, record.pluginName, episode.episodeNumber);
        }
      }
      return [
        '${summary.downloading} 集下载中',
        if (speed > 0) formatSpeed(speed),
      ].join(' · ');
    }
    if (summary.isActive) {
      return '正在准备 ${summary.resolving + summary.pending} 集';
    }
    if (!summary.isFinished) {
      return '${summary.total - summary.completed} 集未完成';
    }
    return [
      '${records.length} 部番剧',
      if (summary.completedBytes > 0) formatBytes(summary.completedBytes),
    ].join(' · ');
  }

  Widget _buildSection(
    String? title,
    List<DownloadRecord> records,
    String? current,
  ) =>
      DownloadSection(
        title: title,
        items: records,
        itemBuilder: (record, {required first, required last}) =>
            DownloadRecordTile(
          key: ValueKey(record.key),
          record: record,
          first: first,
          last: last,
          selected: record.key == current,
          onToggle: () => _controller.toggleRecordDownloads(record),
          onTap: current == null
              ? () => context.pushNamed('/settings/download/detail',
                  arguments: record.key)
              : () => setState(() => _detailKey = record.key),
        ),
      );
}
