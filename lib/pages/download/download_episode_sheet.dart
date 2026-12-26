import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:scrollview_observer/scrollview_observer.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/utils/episode_url.dart';

class DownloadEpisodeSheet extends StatefulWidget {
  final int road;
  final VideoPageController videoPageController;

  const DownloadEpisodeSheet({
    super.key,
    required this.road,
    required this.videoPageController,
  });

  @override
  State<DownloadEpisodeSheet> createState() => _DownloadEpisodeSheetState();
}

class _DownloadEpisodeSheetState extends State<DownloadEpisodeSheet> {
  VideoPageController get videoPageController => widget.videoPageController;
  final DownloadController downloadController = inject<DownloadController>();
  final GridObserverController _observerController = GridObserverController();

  final Set<int> _selectedEpisodes = {};
  bool _didJumpToPlayingEpisode = false;

  Road get currentRoadData => videoPageController.roadList[widget.road];
  int get episodeCount => currentRoadData.data.length;

  @override
  Widget build(BuildContext context) {
    final queuedKeys = downloadController.queuedPageKeys(
      videoPageController.bangumiItem.id,
      videoPageController.currentPlugin.name,
      videoPageController.src,
    );
    final selectableEpisodes = <int>[
      for (int i = 1; i <= episodeCount; i++)
        if (!queuedKeys.contains(episodeUrlKey(currentRoadData.data[i - 1]))) i,
    ];
    final downloadedCount = episodeCount - selectableEpisodes.length;
    final allSelected = selectableEpisodes.isNotEmpty &&
        _selectedEpisodes.length == selectableEpisodes.length;

    return LayoutBuilder(builder: (context, constraints) {
      // Reserve header, actions and one episode row even on short windows.
      final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final minSize = (240 * math.max(1.0, textScale) / constraints.maxHeight)
          .clamp(0.3, 1.0);
      return DraggableScrollableSheet(
        initialChildSize: math.max(0.6, minSize),
        minChildSize: minSize,
        maxChildSize: math.max(0.9, minSize),
        expand: false,
        builder: (context, scrollController) {
          _observerController.controller = scrollController;
          if (!_didJumpToPlayingEpisode) {
            _didJumpToPlayingEpisode = true;
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              await Future<void>.delayed(Duration.zero);
              final playbackEpisode = videoPageController.playbackEpisode;
              if (!mounted ||
                  playbackEpisode.road != widget.road ||
                  episodeCount == 0 ||
                  !scrollController.hasClients) {
                return;
              }
              final index =
                  (playbackEpisode.episode - 1).clamp(0, episodeCount - 1);
              await _observerController.jumpTo(
                index: index,
                isFixedHeight: true,
              );
            });
          }
          return Column(
            children: [
              MaterialBottomSheetHeader(
                title: '下载选集',
                description: downloadedCount > 0
                    ? '$episodeCount 集 · 已添加 $downloadedCount 集'
                    : '共 $episodeCount 集',
                onClose: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: GridViewObserver(
                  controller: _observerController,
                  child: GridView.builder(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 160,
                      crossAxisSpacing: 8,
                      mainAxisSpacing: 8,
                      mainAxisExtent: 56,
                    ),
                    itemCount: episodeCount,
                    itemBuilder: (context, index) {
                      final episodeNumber = index + 1;
                      final episodeUrl = currentRoadData.data[index];
                      final isDownloaded =
                          queuedKeys.contains(episodeUrlKey(episodeUrl));
                      final isSelected =
                          _selectedEpisodes.contains(episodeNumber);
                      return _EpisodeTile(
                        identifier: currentRoadData.identifier[index],
                        isDownloaded: isDownloaded,
                        isSelected: isSelected,
                        onTap: isDownloaded
                            ? null
                            : () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedEpisodes.remove(episodeNumber);
                                  } else {
                                    _selectedEpisodes.add(episodeNumber);
                                  }
                                });
                              },
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: selectableEpisodes.isEmpty
                            ? null
                            : () {
                                setState(() {
                                  _selectedEpisodes.clear();
                                  if (!allSelected) {
                                    _selectedEpisodes
                                        .addAll(selectableEpisodes);
                                  }
                                });
                              },
                        // Reserve the widest label to keep the action width stable.
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const Opacity(opacity: 0, child: Text('取消全选')),
                            Text(allSelected ? '取消全选' : '全选'),
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: _selectedEpisodes.isEmpty
                              ? null
                              : () => _startBatchDownload(context),
                          icon: const Icon(Icons.download_rounded),
                          label: Text(_selectedEpisodes.isEmpty
                              ? '选择集数'
                              : '下载 ${_selectedEpisodes.length} 集'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );
    });
  }

  Future<void> _startBatchDownload(BuildContext context) async {
    final plugin = videoPageController.currentPlugin;
    final bangumiItem = videoPageController.bangumiItem;

    final sortedEpisodes = _selectedEpisodes.toList()..sort();

    final sourceId = videoPageController.src;
    final sourceTitle = videoPageController.title;
    final road = widget.road;
    final roadData = currentRoadData;
    Navigator.pop(context);
    var added = 0;
    try {
      for (final episodeNumber in sortedEpisodes) {
        final episodePageUrl = roadData.data[episodeNumber - 1];
        final identifier = roadData.identifier[episodeNumber - 1];

        final accepted = await downloadController.startDownload(
          bangumiId: bangumiItem.id,
          bangumiName: bangumiItem.nameCn.isNotEmpty
              ? bangumiItem.nameCn
              : bangumiItem.name,
          bangumiCover: bangumiItem.images['large'] ?? '',
          pluginName: plugin.name,
          sourceId: sourceId,
          sourceTitle: sourceTitle,
          episodeNumber: episodeNumber,
          episodeName: identifier,
          road: road,
          episodePageUrl: episodePageUrl,
        );
        if (accepted) added++;
      }
    } catch (error) {
      KazumiDialog.showToast(message: '已添加 $added 集，其余集数添加失败');
      return;
    }

    KazumiDialog.showToast(
      message: added == 0 ? '没有新集数可添加' : '已添加 $added 集到下载队列，可在下载管理中查看',
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({
    required this.identifier,
    required this.isDownloaded,
    required this.isSelected,
    this.onTap,
  });

  final String identifier;
  final bool isDownloaded;
  final bool isSelected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = isDownloaded
        ? colorScheme.surfaceContainerLow
        : isSelected
            ? colorScheme.secondaryContainer
            : colorScheme.surfaceContainerLow;
    final foregroundColor = isDownloaded
        ? colorScheme.outline
        : isSelected
            ? colorScheme.onSecondaryContainer
            : colorScheme.onSurface;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(isSelected ? 28 : 16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(isSelected ? 28 : 16),
          onTap: onTap,
          child: Stack(
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    identifier,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: foregroundColor),
                  ),
                ),
              ),
              if (isDownloaded)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Icon(
                    Icons.download_done_rounded,
                    size: 14,
                    color: colorScheme.outline,
                  ),
                )
              else
                Positioned(
                  top: 8,
                  right: 8,
                  child: AnimatedScale(
                    scale: isSelected ? 1 : 0,
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOutCubic,
                    child: Icon(
                      Icons.check_circle_rounded,
                      size: 14,
                      color: colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
