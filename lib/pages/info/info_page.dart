import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:window_manager/window_manager.dart';

import 'package:kazumi/bean/appbar/drag_to_move_bar.dart' as dtb;
import 'package:kazumi/bean/card/bangumi_info_card.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/info/info_actions_menu.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/info_tabview.dart';
import 'package:kazumi/pages/info/rating_review_dialog.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/info/batch_download_sheet.dart';
import 'package:kazumi/pages/info/source_health.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/services/plugin/plugin_search_service.dart';
import 'package:kazumi/services/video_source/video_speed_probe.dart';
import 'package:kazumi/services/storage/storage.dart';

class InfoPage extends StatefulWidget {
  const InfoPage({
    super.key,
    required this.inputBangumiItem,
    required this.infoController,
    required this.pluginsController,
  });

  final BangumiItem inputBangumiItem;
  final InfoController infoController;
  final PluginsController pluginsController;

  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage>
    with SingleTickerProviderStateMixin {
  static const List<String> _infoTabs = <String>[
    '概览',
    '吐槽',
    '角色',
    '关联',
    '制作人员',
  ];
  static const Duration _minimumBangumiInfoLoadingDuration =
      Duration(milliseconds: 600);

  InfoController get infoController => widget.infoController;
  late final PluginSearchService _sourceSearch;
  /// Two probes run side by side; each owns one hidden WebView.
  final List<VideoSpeedProbe> _videoLanes = [VideoSpeedProbe(), VideoSpeedProbe()];
  final List<bool> _laneBusy = [false, false];
  final List<String> _videoQueue = [];

  /// Episode lists per source for batch download.
  final Map<String, Future<List<Road>>> _roadsCache = {};
  late final TabController infoTabController;
  late final bool showRating;

  bool commentsIsLoading = false;
  bool charactersIsLoading = false;
  bool commentsQueryTimeout = false;
  bool commentsHasLoaded = false;
  bool charactersQueryTimeout = false;
  bool charactersIsEmpty = false;
  bool staffIsLoading = false;
  bool staffQueryTimeout = false;
  bool staffIsEmpty = false;
  bool _showBangumiInfoSkeleton = false;

  bool get _isShowingBangumiInfoSkeleton =>
      infoController.isLoading || _showBangumiInfoSkeleton;

  bool _needsBangumiInfoRefresh(BangumiItem bangumiItem) {
    final votesCount = bangumiItem.votesCount;
    final missingVoteDistribution =
        votesCount.isEmpty || bangumiItem.votes <= 0 || votesCount.length < 10;
    return bangumiItem.summary == '' || missingVoteDistribution;
  }

  Future<void> loadCharacters() async {
    if (charactersIsLoading) return;
    setState(() {
      charactersIsLoading = true;
      charactersQueryTimeout = false;
      charactersIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiCharactersByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          if (infoController.characterList.isEmpty) {
            charactersIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load characters', error: e);
      if (mounted) {
        setState(() {
          charactersIsLoading = false;
          charactersQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadStaff() async {
    if (staffIsLoading) return;
    setState(() {
      staffIsLoading = true;
      staffQueryTimeout = false;
      staffIsEmpty = false;
    });
    try {
      await infoController
          .queryBangumiStaffsByID(infoController.bangumiItem.id);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          if (infoController.staffList.isEmpty) {
            staffIsEmpty = true;
          }
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load staff', error: e);
      if (mounted) {
        setState(() {
          staffIsLoading = false;
          staffQueryTimeout = true;
        });
      }
    }
  }

  Future<void> loadRelations() async {
    try {
      await infoController
          .queryBangumiRelationsByID(infoController.bangumiItem.id);
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load relations', error: e);
    }
  }

  Future<void> loadMoreComments({bool loadMore = false}) async {
    if (commentsIsLoading) return;
    setState(() {
      commentsIsLoading = true;
      commentsQueryTimeout = false;
    });
    try {
      await infoController.queryBangumiCommentsByID(
          infoController.bangumiItem.id,
          refresh: !loadMore);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsHasLoaded = true;
        });
      }
    } catch (e) {
      KazumiLogger().e('InfoPage: failed to load comments', error: e);
      if (mounted) {
        setState(() {
          commentsIsLoading = false;
          commentsQueryTimeout = true;
        });
      }
    }
  }

  Future<void> _openReviewEditor() async {
    final token =
        GStorage.getSetting(SettingsKeys.bangumiAccessToken).toString().trim();
    if (token.isEmpty) {
      KazumiDialog.showToast(message: '请先在同步设置中绑定 Bangumi');
      return;
    }
    final localType = infoController.collectController
        .getCollectType(infoController.bangumiItem);
    if (localType == 0) {
      KazumiDialog.showToast(message: '请先追番');
      return;
    }
    final editing =
        infoController.bangumiItem.interest?.hasReviewContent ?? false;
    final submitted = await showRatingReviewDialog(
      context,
      bangumiItem: infoController.bangumiItem,
      onSubmit: (review) =>
          infoController.rateBangumi(review, localType: localType),
    );
    if (submitted == true && mounted) {
      setState(() {});
      KazumiDialog.showToast(
        context: context,
        message: editing ? '吐槽已更新' : '吐槽已发表',
      );
    }
  }

  @override
  void initState() {
    super.initState();
    infoController.bangumiItem = widget.inputBangumiItem;
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.staffList.clear();
    infoController.clearRelations();
    infoController.pluginSearchResponseList.clear();
    if (_needsBangumiInfoRefresh(infoController.bangumiItem)) {
      _showBangumiInfoSkeleton = true;
      _loadBangumiInfo();
    }
    infoTabController = TabController(length: _infoTabs.length, vsync: this);
    showRating = GStorage.getSetting(SettingsKeys.showRating);
    infoTabController.addListener(onInfoTabChanged);
    _sourceSearch = PluginSearchService(
      infoController: infoController,
      pluginsController: widget.pluginsController,
    );
    // Test every source as soon as the page opens, so the sheet is ready
    // (and ranked) by the time the user presses 开始观看.
    WidgetsBinding.instance.addPostFrameCallback((_) => _testAllSources());
  }

  String get _sourceKeyword {
    final item = infoController.bangumiItem;
    return item.nameCn.isEmpty ? item.name : item.nameCn;
  }

  Future<void> _testAllSources() async {
    if (!mounted || widget.pluginsController.pluginList.isEmpty) return;
    await _sourceSearch.queryAllSource(_sourceKeyword);
    if (!mounted) return;
    // Then load real video from every source with results, fastest
    // searches first, so the list can be ordered by video load time.
    _probeAllVideo();
  }

  /// 重新测试全部: search and video again from scratch.
  Future<void> _retestAll() async {
    _stopVideoProbes();
    infoController.videoProbe.clear();
    await _testAllSources();
  }

  SourceHealthSummary _sourceSummary() => SourceHealthSummary.from(
        order: [
          for (final plugin in widget.pluginsController.pluginList) plugin.name,
        ],
        status: infoController.pluginSearchStatus,
        latency: infoController.pluginSearchLatency,
        responses: infoController.pluginSearchResponseList,
        video: infoController.videoProbe,
      );

  /// Queues a video test for [name] (also used for 重测).
  void _probeVideo(String name) {
    if (!mounted) return;
    if (_videoQueue.contains(name) ||
        (infoController.videoProbe[name]?.isRunning ?? false)) {
      return;
    }
    _videoQueue.add(name);
    infoController.videoProbe[name] =
        const VideoProbeResult(VideoProbeStage.queued);
    _pumpVideoQueue();
  }

  void _pumpVideoQueue() {
    for (var lane = 0; lane < _videoLanes.length; lane++) {
      if (_laneBusy[lane] || _videoQueue.isEmpty || !mounted) continue;
      final name = _videoQueue.removeAt(0);
      final item = infoController.pluginSearchResponseList
          .where((r) => r.pluginName == name && r.data.isNotEmpty)
          .map((r) => r.data.first)
          .firstOrNull;
      final plugin = widget.pluginsController.pluginList
          .where((p) => p.name == name)
          .firstOrNull;
      if (item == null || plugin == null) {
        infoController.videoProbe.remove(name);
        continue;
      }
      _laneBusy[lane] = true;
      _videoLanes[lane].probe(plugin, item, (result) {
        if (mounted) infoController.videoProbe[name] = result;
      }).whenComplete(() {
        _laneBusy[lane] = false;
        if (mounted) _pumpVideoQueue();
      });
    }
  }

  void _probeAllVideo() {
    for (final source in _sourceSummary().sources) {
      if (source.resultCount > 0) _probeVideo(source.name);
    }
  }

  List<DownloadCandidate> _downloadCandidates() {
    final candidates = <DownloadCandidate>[];
    for (final source in _sourceSummary().sources) {
      if (source.resultCount == 0) continue;
      final item = infoController.pluginSearchResponseList
          .where((r) => r.pluginName == source.name && r.data.isNotEmpty)
          .map((r) => r.data.first)
          .firstOrNull;
      final plugin = widget.pluginsController.pluginList
          .where((p) => p.name == source.name)
          .firstOrNull;
      if (item == null || plugin == null) continue;
      candidates.add(DownloadCandidate(
        plugin: plugin,
        item: item,
        tier: source.tier,
        video: source.video,
      ));
    }
    return candidates;
  }

  Future<List<Road>> _loadRoads(DownloadCandidate source) {
    final key = '${source.name}|${source.item.src}';
    final future = _roadsCache.putIfAbsent(
        key, () => source.plugin.queryChapterRoads(source.item.src));
    future.catchError((Object _) {
      _roadsCache.remove(key);
      return <Road>[];
    });
    return future;
  }

  void _openBatchDownload() {
    final candidates = _downloadCandidates();
    if (candidates.isEmpty) {
      KazumiDialog.showToast(message: '还没有可下载的来源，请等测试完成');
      return;
    }
    showAdaptiveBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.9,
      builder: (_) => BatchDownloadSheet(
        bangumiItem: infoController.bangumiItem,
        candidates: candidates,
        loadRoads: _loadRoads,
      ),
    );
  }

  /// Frees the network for the player.
  void _stopVideoProbes() {
    _videoQueue.clear();
    for (final lane in _videoLanes) {
      lane.cancelAll();
    }
    infoController.videoProbe.removeWhere((_, result) => result.isRunning);
  }

  void onInfoTabChanged() {
    final index = infoTabController.index;
    if (index == 1) {
      onCommentsTabSelected();
    }
    if (index == 2 &&
        infoController.characterList.isEmpty &&
        !charactersIsLoading &&
        !charactersIsEmpty &&
        !charactersQueryTimeout) {
      loadCharacters();
    }
    if (index == 3 && infoController.canLoadRelations) {
      loadRelations();
    }
    if (index == 4 &&
        infoController.staffList.isEmpty &&
        !staffIsLoading &&
        !staffIsEmpty &&
        !staffQueryTimeout) {
      loadStaff();
    }
  }

  Future<void> onCommentsTabSelected() async {
    final interest = infoController.bangumiItem.interest;
    final token =
        GStorage.getSetting(SettingsKeys.bangumiAccessToken).toString().trim();
    if (interest != null && token.isNotEmpty) {
      final updated = await infoController.fillInterestUserProfileIfNeeded();
      if (!mounted) return;
      if (updated) {
        setState(() {});
      }
    }
    if (infoController.commentsList.isEmpty &&
        !commentsIsLoading &&
        !commentsHasLoaded &&
        !commentsQueryTimeout) {
      loadMoreComments();
    }
  }

  @override
  void dispose() {
    _sourceSearch.cancel();
    _videoQueue.clear();
    for (final lane in _videoLanes) {
      unawaited(lane.dispose());
    }
    infoController.videoProbe.clear();
    infoController.pluginSearchStatus.clear();
    infoController.pluginSearchLatency.clear();
    infoTabController.removeListener(onInfoTabChanged);
    infoController.characterList.clear();
    infoController.clearComments();
    infoController.staffList.clear();
    infoController.clearRelations();
    infoController.pluginSearchResponseList.clear();
    infoTabController.dispose();
    super.dispose();
  }

  Future<void> _loadBangumiInfo() async {
    final loadingStartedAt = DateTime.now();
    try {
      // Attach metadata without replacing rendered image URLs.
      await infoController.queryBangumiInfoByID(
        infoController.bangumiItem.id,
        type: 'attach',
      );
    } catch (e) {
      KazumiLogger()
          .e('InfoPage: failed to query bangumi info by ID', error: e);
    } finally {
      if (mounted) {
        await _waitForMinimumBangumiInfoLoadingDuration(loadingStartedAt);
      }
      if (mounted) {
        setState(() {
          _showBangumiInfoSkeleton = false;
        });
      }
    }
  }

  void _startWatching() {
    if (widget.pluginsController.pluginList.isEmpty) {
      KazumiDialog.showToast(
        message: '还没有规则，无法开始观看',
        showActionButton: true,
        actionLabel: '添加规则',
        onActionPressed: () {
          if (mounted) context.pushNamed('/settings/plugin/');
        },
        duration: const Duration(seconds: 4),
      );
      return;
    }
    showAdaptiveBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.88,
      builder: (_) => SourceSheet(
        infoController: infoController,
        searchService: _sourceSearch,
        onStartPlayback: _stopVideoProbes,
        onProbeVideo: _probeVideo,
        onProbeAllVideo: _probeAllVideo,
        onRetestAll: _retestAll,
        onBatchDownload: () {
          Navigator.of(context).pop();
          _openBatchDownload();
        },
      ),
    );
  }

  Future<void> _waitForMinimumBangumiInfoLoadingDuration(
      DateTime loadingStartedAt) async {
    final elapsed = DateTime.now().difference(loadingStartedAt);
    final remaining = _minimumBangumiInfoLoadingDuration - elapsed;
    if (remaining > Duration.zero) {
      await Future.delayed(remaining);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showWindowButton = DesktopWindowConfig.showWindowButton;
    final topOffset = Platform.isMacOS && showWindowButton ? 22.0 : 0.0;
    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
          return <Widget>[
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverAppBar.medium(
                title: EmbeddedNativeControlArea(
                  child: dtb.DragToMoveArea(
                    child: Container(
                      width: double.infinity,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        infoController.bangumiItem.nameCn == ''
                            ? infoController.bangumiItem.name
                            : infoController.bangumiItem.nameCn,
                      ),
                    ),
                  ),
                ),
                automaticallyImplyLeading: false,
                scrolledUnderElevation: 0.0,
                leading: EmbeddedNativeControlArea(
                  child: IconButton(
                    onPressed: () {
                      context.maybePop();
                    },
                    icon: Icon(Icons.arrow_back),
                  ),
                ),
                actions: [
                  if (innerBoxIsScrolled)
                    EmbeddedNativeControlArea(
                      child: CollectButton(
                        bangumiItem: infoController.bangumiItem,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  EmbeddedNativeControlArea(
                    child: InfoActionsMenu(
                      bangumiItem: infoController.bangumiItem,
                    ),
                  ),
                  // Windows / Linux: min/max/close live in the app-wide
                  // title strip.
                  if (Platform.isMacOS && !showWindowButton)
                    CloseButton(onPressed: () => windowManager.close()),
                  SizedBox(width: 8),
                ],
                toolbarHeight: kToolbarHeight + topOffset,
                stretch: true,
                centerTitle: false,
                expandedHeight:
                    308 + kTextTabBarHeight + kToolbarHeight + topOffset,
                collapsedHeight: kTextTabBarHeight +
                    kToolbarHeight +
                    MediaQuery.paddingOf(context).top +
                    topOffset,
                flexibleSpace: FlexibleSpaceBar(
                  collapseMode: CollapseMode.pin,
                  background: Observer(builder: (context) {
                    final showBangumiInfoSkeleton =
                        _isShowingBangumiInfoSkeleton;
                    return Stack(
                      children: [
                        if (!showBangumiInfoSkeleton)
                          Positioned.fill(
                            bottom: kTextTabBarHeight,
                            child: IgnorePointer(
                              child: _InfoHeaderBackground(
                                imageUrl: infoController
                                        .bangumiItem.images['large'] ??
                                    '',
                              ),
                            ),
                          ),
                        SafeArea(
                          bottom: false,
                          child: EmbeddedNativeControlArea(
                            child: Align(
                              alignment: Alignment.topCenter,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(
                                    16, kToolbarHeight, 16, 0),
                                child: BangumiInfoCardV(
                                  bangumiItem: infoController.bangumiItem,
                                  isLoading: showBangumiInfoSkeleton,
                                  showRating: showRating,
                                ),
                              ),
                            ),
                          ),
                        ),
                        // The toolbar row above the card: drag the window
                        // from anywhere there, not just the collapsed title.
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: MediaQuery.paddingOf(context).top +
                              kToolbarHeight +
                              topOffset,
                          child: const dtb.DragToMoveArea(
                            child: SizedBox.expand(),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
                forceElevated: innerBoxIsScrolled,
                bottom: TabBar(
                  controller: infoTabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.center,
                  dividerHeight: 0,
                  tabs: _infoTabs.map((name) => Tab(text: name)).toList(),
                ),
              ),
            ),
          ];
        },
        body: Observer(builder: (context) {
          final showBangumiInfoSkeleton = _isShowingBangumiInfoSkeleton;
          return InfoTabView(
            tabController: infoTabController,
            bangumiItem: infoController.bangumiItem,
            commentsQueryTimeout: commentsQueryTimeout,
            commentsHasLoaded: commentsHasLoaded,
            charactersQueryTimeout: charactersQueryTimeout,
            charactersIsEmpty: charactersIsEmpty,
            staffQueryTimeout: staffQueryTimeout,
            staffIsEmpty: staffIsEmpty,
            loadMoreComments: loadMoreComments,
            loadCharacters: loadCharacters,
            loadStaff: loadStaff,
            commentsList: infoController.commentsList.toList(growable: false),
            commentsIsLoading: commentsIsLoading,
            onWriteReview: _openReviewEditor,
            characterList: infoController.characterList,
            staffList: infoController.staffList,
            relationList: infoController.relationList,
            relationsIsLoading: infoController.relationsIsLoading,
            relationsQueryTimeout: infoController.relationsQueryTimeout,
            relationsHasLoaded: infoController.relationsHasLoaded,
            loadRelations: loadRelations,
            isLoading: showBangumiInfoSkeleton,
          );
        }),
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (widget.pluginsController.pluginList.isNotEmpty)
            Observer(builder: (context) {
              final summary = _sourceSummary();
              return _SourceHealthPill(
                summary: summary,
                onTap: _startWatching,
                onRetest: summary.isTesting ? null : _retestAll,
                onDownload:
                    summary.playable > 0 ? _openBatchDownload : null,
              );
            }),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            tooltip: '开始观看',
            onPressed: _startWatching,
            label: const Text('开始观看'),
            icon: const Icon(Icons.play_arrow_rounded),
          ),
        ],
      ),
    );
  }
}

class _InfoHeaderBackground extends StatelessWidget {
  const _InfoHeaderBackground({
    required this.imageUrl,
  });

  static const double _downsample = 0.5;
  static const double _blurSigma = 15.0;
  static const double _opacity = 0.4;
  static const double _edgeBleed = 32.0;
  static const double _bottomFeatherHeight = 48.0;

  final String imageUrl;

  @override
  Widget build(BuildContext context) {
    if (imageUrl.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        if (width <= 0 || height <= 0) {
          return const SizedBox.shrink();
        }

        final rasterWidth = width * _downsample;
        final rasterHeight = (height + _edgeBleed) * _downsample;

        final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ShaderMask(
                shaderCallback: (bounds) {
                  return const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white,
                      Colors.transparent,
                    ],
                    stops: [0.8, 1],
                  ).createShader(bounds);
                },
                child: Align(
                  alignment: Alignment.topCenter,
                  child: RepaintBoundary(
                    child: Transform.scale(
                      scale: 1 / _downsample,
                      alignment: Alignment.topCenter,
                      filterQuality: FilterQuality.low,
                      child: SizedBox(
                        width: rasterWidth,
                        height: rasterHeight,
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: _blurSigma * _downsample,
                            sigmaY: _blurSigma * _downsample,
                          ),
                          child: NetworkImgLayer(
                            src: imageUrl,
                            width: rasterWidth,
                            height: rasterHeight,
                            fadeInDuration: Duration.zero,
                            fadeOutDuration: Duration.zero,
                            filterQuality: FilterQuality.low,
                            color: Colors.white.withValues(alpha: _opacity),
                            colorBlendMode: BlendMode.modulate,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _bottomFeatherHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        backgroundColor.withValues(alpha: 0),
                        backgroundColor.withValues(alpha: 0.55),
                        backgroundColor,
                      ],
                      stops: const [0, 0.72, 1],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Compact connection overview shown above the 开始观看 button.
class _SourceHealthPill extends StatelessWidget {
  const _SourceHealthPill({
    required this.summary,
    required this.onTap,
    this.onRetest,
    this.onDownload,
  });

  final SourceHealthSummary summary;
  final VoidCallback onTap;

  /// 重新测试 (search + video); null while a search test is running.
  final VoidCallback? onRetest;

  /// 批量下载; null until a source is usable.
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final best = summary.best;
    final done = summary.total - summary.testing;

    final SourceTier lightTier;
    final String headline;
    String? detail;
    if (best != null) {
      lightTier = best.tier;
      headline = '可用 ${summary.playable}/${summary.total}';
      final video = best.video;
      detail = video?.grade != null
          ? '${best.tier.label}：${best.name} · 起播 ${formatLatency(video!.startupMs)} · ${formatSpeed(video.bytesPerSecond)}'
          : '${best.tier.label}：${best.name} · 搜索 ${formatLatency(best.latencyMs)}'
              '${summary.isVideoTesting ? ' · 视频测速中' : ''}';
    } else if (summary.isTesting) {
      lightTier = SourceTier.testing;
      headline = '测试来源 $done/${summary.total}';
    } else {
      lightTier = SourceTier.unavailable;
      headline = '没有可用来源';
      detail = '可在来源列表中修改检索词或重试';
    }
    final light = best == null && !summary.isTesting
        ? colors.error
        : lightTier.color(colors);

    return Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.96),
      elevation: 2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (best == null && !summary.isTesting)
                Icon(Icons.wifi_off_rounded, size: 16, color: light)
              else
                SourceStatusDot(tier: lightTier, size: 12),
              const SizedBox(width: 10),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(headline,
                          style: theme.textTheme.labelLarge
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      if (summary.isTesting && best != null) ...[
                        const SizedBox(width: 6),
                        Text('测试中 $done/${summary.total}',
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: colors.onSurfaceVariant)),
                      ],
                    ],
                  ),
                  if (detail != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 240),
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ),
                ],
              ),
              if (summary.total > 0) ...[
                const SizedBox(width: 12),
                _SegmentBar(summary: summary),
              ],
              const SizedBox(width: 4),
              IconButton(
                tooltip: '重新测试',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: onRetest,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: '批量下载',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: onDownload,
                icon: const Icon(Icons.download_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tiny bar per source, colored by tier – a signal-strength style
/// glance at the whole source list.
class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.summary});

  final SourceHealthSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visible = summary.sources.take(16).toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final s in visible)
          Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Tooltip(
              message: '${s.name}：${s.tier.label} ${formatLatency(s.latencyMs)}',
              child: Container(
                width: 4,
                height: 6.0 + s.tier.stars * 4,
                decoration: BoxDecoration(
                  color: s.tier.isHidden
                      ? colors.outlineVariant
                      : s.tier.color(colors),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
