import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/info/episode_start_picker.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/source_health.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/captcha_verification_service.dart';
import 'package:kazumi/services/plugin/plugin_search_service.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/storage/settings_keys.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_source/video_speed_probe.dart';
import 'package:kazumi/utils/device.dart';
import 'package:url_launcher/url_launcher.dart';

part 'source_alias_dialog.dart';
part 'source_captcha_flow.dart';
part 'source_sheet_view.dart';

class SourceSheet extends StatefulWidget {
  const SourceSheet({
    super.key,
    required this.infoController,
    this.searchService,
    this.onStartPlayback,
    this.onProbeVideo,
    this.onProbeAllVideo,
    this.onRetestAll,
    this.onBatchDownload,
  });

  final InfoController infoController;

  /// Search started by the info page. When given, the sheet reuses its
  /// results instead of searching again, and does not cancel it on close.
  final PluginSearchService? searchService;

  /// Called right before the player opens (e.g. to stop background tests
  /// competing with the video for bandwidth).
  final VoidCallback? onStartPlayback;

  /// Starts a video speed test for one source / all playable sources.
  final ValueChanged<String>? onProbeVideo;
  final VoidCallback? onProbeAllVideo;

  /// Re-runs the search test and then the video test of every source.
  final VoidCallback? onRetestAll;
  final VoidCallback? onBatchDownload;

  @override
  State<SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<SourceSheet> with KazumiDialogOwner {
  final CollectController _collectController = inject<CollectController>();
  final PluginsController _pluginsController = inject<PluginsController>();
  final HistoryController _historyController = inject<HistoryController>();
  final Map<String, String> _sourceKeywords = {};

  late final String _keyword;
  late final PluginSearchService _searchService;
  late final _SourceCaptchaFlow _captchaFlow;
  late final bool _ownsSearchService;

  @override
  void initState() {
    super.initState();
    final item = widget.infoController.bangumiItem;
    _keyword = item.nameCn.isEmpty ? item.name : item.nameCn;
    _ownsSearchService = widget.searchService == null;
    _searchService = widget.searchService ??
        PluginSearchService(
          infoController: widget.infoController,
          pluginsController: _pluginsController,
        );
    _captchaFlow = _SourceCaptchaFlow(
      onVerified: _showVerifiedResult,
      onCancelled: (plugin) => _retry(plugin.name),
    );
    if (!_searchService.hasStarted) _searchService.queryAllSource(_keyword);
  }

  @override
  void dispose() {
    if (_ownsSearchService) _searchService.cancel();
    _captchaFlow.dispose();
    super.dispose();
  }

  String _keywordFor(String name) => _sourceKeywords[name] ?? _keyword;

  Plugin _pluginFor(String name) =>
      _pluginsController.pluginList.firstWhere((plugin) => plugin.name == name);

  void _querySource(String keyword, String pluginName) {
    final trimmed = keyword.trim();
    if (!mounted || trimmed.isEmpty) return;
    setState(() => _sourceKeywords[pluginName] = trimmed);
    _searchService.querySource(trimmed, pluginName);
  }

  void _retry(String name) => _querySource(_keywordFor(name), name);

  void _showVerifiedResult(Plugin plugin, String pageHtml) {
    if (!mounted) return;
    if (_searchService.applyHarvestedSearchResult(plugin.name, pageHtml)) {
      KazumiDialog.showToast(message: '验证成功');
      return;
    }
    _captchaFlow.showSuccess(
      plugin.name,
      onComplete: () => _retry(plugin.name),
    );
  }

  Future<void> _openInBrowser(String name) async {
    final plugin = _pluginFor(name);
    final targetUrl = plugin.usesApiSearch
        ? plugin.baseUrl
        : plugin.searchURL.replaceAll(
            '@keyword',
            Uri.encodeQueryComponent(_keywordFor(name)),
          );
    try {
      if (await launchUrl(Uri.parse(targetUrl),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (error) {
      KazumiLogger().w('SourceSheet: failed to open browser', error: error);
    }
    if (mounted) KazumiDialog.showToast(message: '无法打开浏览器，请稍后重试');
  }

  /// Every source with results, fastest first; the chosen one keeps the
  /// exact result the user picked.
  List<VideoSourceOption> _rankedSourceOptions(
      Plugin chosen, SearchItem chosenItem) {
    final summary = SourceHealthSummary.from(
      order: [for (final p in _pluginsController.pluginList) p.name],
      status: widget.infoController.pluginSearchStatus,
      latency: widget.infoController.pluginSearchLatency,
      responses: widget.infoController.pluginSearchResponseList,
      video: widget.infoController.videoProbe,
    );
    final options = <VideoSourceOption>[];
    for (final source in summary.sources) {
      if (source.resultCount == 0 && source.name != chosen.name) continue;
      final plugin = _pluginsController.pluginList
          .where((p) => p.name == source.name)
          .firstOrNull;
      if (plugin == null) continue;
      final item = source.name == chosen.name
          ? chosenItem
          : widget.infoController.pluginSearchResponseList
              .where((r) => r.pluginName == source.name && r.data.isNotEmpty)
              .map((r) => r.data.first)
              .firstOrNull;
      if (item == null) continue;
      options.add(VideoSourceOption(
        plugin: plugin,
        item: item,
        recommendation: recommendationLabel(source.video),
      ));
    }
    return options;
  }

  Future<void> _openSearchItem(String name, SearchItem searchItem) async {
    if (dialogs.isRunning) return;
    final plugin = _pluginFor(name);
    await dialogs.run((task) async {
      final cancelToken = RuleCancelToken();
      final roads = await task.loading(
        message: '正在获取播放列表',
        barrierDismissible: isDesktop(),
        onCancel: cancelToken.cancel,
        action: () =>
            plugin.queryChapterRoads(searchItem.src, cancelToken: cancelToken),
      );
      if (roads.isEmpty) throw ChapterErrorException(plugin.name);
      // Ask which playlist / episode to start from; closing cancels.
      final start = await task.showSheet<EpisodeStart>(
        maxHeightFactor: 0.9,
        builder: (_) => EpisodeStartPicker(
          bangumiItem: widget.infoController.bangumiItem,
          pluginName: plugin.name,
          title: searchItem.name,
          roads: roads,
          historyController: _historyController,
        ),
      );
      widget.onStartPlayback?.call();
      final sources = _rankedSourceOptions(plugin, searchItem);
      task.withContext((context) => context.pushNamed(
            '/video/',
            arguments: OnlineVideoPlaybackArgs(
              bangumiItem: widget.infoController.bangumiItem,
              plugin: plugin,
              title: searchItem.name,
              src: searchItem.src,
              roads: roads,
              startEpisode: start.episode,
              startRoad: start.road,
              startOffsetSeconds: start.offsetSeconds,
              sources: sources,
            ),
          ));
    }, onError: (error, stackTrace) {
      KazumiLogger().w('SourceSheet: failed to query playlist', error: error);
      KazumiDialog.showToast(message: '未能获取播放列表，请重试或选择其他结果');
    });
  }

  void _showAliasPicker(String pluginName) {
    if (widget.infoController.bangumiItem.alias.isEmpty) {
      KazumiDialog.showToast(message: '无可用别名，试试修改检索关键词');
      return;
    }
    _showAliasPickerDialog(
      sourceName: pluginName,
      aliases: widget.infoController.bangumiItem.alias,
      onAliasSelected: (alias) => _querySource(alias, pluginName),
      onAliasesChanged: () => _collectController
          .updateLocalCollect(widget.infoController.bangumiItem),
    );
  }

  void _showCustomKeyword(String pluginName) => _showCustomKeywordDialog(
        initialKeyword: _keywordFor(pluginName),
        sourceName: pluginName,
        onSubmit: (keyword) {
          final item = widget.infoController.bangumiItem;
          if (!item.alias.contains(keyword)) {
            item.alias.add(keyword);
            _collectController.updateLocalCollect(item);
          }
          _querySource(keyword, pluginName);
        },
      );

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          // Snapshot observable values here; lazy list builders are not tracked.
          final latency = widget.infoController.pluginSearchLatency;
          final video = widget.infoController.videoProbe;
          final groupsByName = {
            for (final plugin in _pluginsController.pluginList)
              plugin.name: _SourceSearchGroup(
                name: plugin.name,
                keyword: _keywordFor(plugin.name),
                status: widget.infoController.pluginSearchStatus[plugin.name] ??
                    PluginSearchStatus.pending,
                results: <SearchItem>[],
                latencyMs: latency[plugin.name],
                video: video[plugin.name],
              ),
          };
          final seenBySource = <String, Set<String>>{};
          String? firstResultSource;
          // Responses follow completion order; groups keep configured order.
          for (final response
              in widget.infoController.pluginSearchResponseList) {
            final group = groupsByName[response.pluginName];
            if (group == null) continue;
            final seen = seenBySource.putIfAbsent(group.name, () => <String>{});
            for (final result in response.data) {
              if (seen.add(result.src)) group.results.add(result);
            }
            if (group.hasResults) firstResultSource ??= group.name;
          }
          // Best first: tier, then response time, then configured order.
          final order = {
            for (final (i, plugin) in _pluginsController.pluginList.indexed)
              plugin.name: i,
          };
          final groups = groupsByName.values.toList()
            ..sort((a, b) => compareSourceHealth(
                  (tier: a.tier, sortMs: a.sortMs, order: order[a.name]!),
                  (tier: b.tier, sortMs: b.sortMs, order: order[b.name]!),
                ));
          final best = groups.where((g) => g.tier.isPlayable).firstOrNull;
          if (best != null) firstResultSource = best.name;
          return _SourceSheetView(
            keyword: _keyword,
            groups: groups,
            firstResultSource: firstResultSource,
            onSourceSearch: _showCustomKeyword,
            onSourceAliasSearch: _showAliasPicker,
            onRetry: _retry,
            onVerify: (name) =>
                _captchaFlow.start(_pluginFor(name), _keywordFor(name)),
            onOpenBrowser: _openInBrowser,
            onPlay: _openSearchItem,
            onProbeVideo: widget.onProbeVideo,
            onProbeAllVideo: widget.onProbeAllVideo,
            onRetestAll: widget.onRetestAll,
            onBatchDownload: widget.onBatchDownload,
            onClose: () => Navigator.of(context).pop(),
          );
        },
      );
}
