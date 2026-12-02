part of 'source_sheet.dart';

const _expandDuration = Duration(milliseconds: 250);
const _expandCurve = Curves.easeInOutCubic;

class _SourceSearchGroup {
  const _SourceSearchGroup({
    required this.name,
    required this.keyword,
    required this.status,
    required this.results,
    this.latencyMs,
    this.video,
  });

  final String name;
  final String keyword;
  final PluginSearchStatus status;
  final List<SearchItem> results;
  final int? latencyMs;
  final VideoProbeResult? video;

  SourceTier get tier => SourceTier.of(
        status: status,
        resultCount: results.length,
        latencyMs: latencyMs,
        video: video,
      );

  int get sortMs => sourceSortMs(video, latencyMs);

  /// Has results, so its video can be tested.
  bool get canProbe =>
      status == PluginSearchStatus.success && results.isNotEmpty;

  bool get isSearching => status == PluginSearchStatus.pending;
  bool get hasResults =>
      status == PluginSearchStatus.success && results.isNotEmpty;

  String get statusLabel => switch (status) {
        PluginSearchStatus.pending => '检索中…',
        PluginSearchStatus.success =>
          results.isEmpty ? '无结果' : '${results.length} 个结果',
        PluginSearchStatus.noResult => '无结果',
        PluginSearchStatus.error => '检索失败',
        PluginSearchStatus.captcha => '需要验证',
      };
}

enum _SourceDisplay { preview, expanded, collapsed }

class _SourceSheetView extends StatefulWidget {
  const _SourceSheetView({
    required this.keyword,
    required this.groups,
    required this.firstResultSource,
    required this.onSourceSearch,
    required this.onSourceAliasSearch,
    required this.onRetry,
    required this.onVerify,
    required this.onOpenBrowser,
    required this.onPlay,
    required this.onClose,
    this.onProbeVideo,
    this.onProbeAllVideo,
    this.onRetestAll,
    this.onBatchDownload,
  });

  final String keyword;
  final List<_SourceSearchGroup> groups;
  final String? firstResultSource;
  final ValueChanged<String> onSourceSearch;
  final ValueChanged<String> onSourceAliasSearch;
  final ValueChanged<String> onRetry;
  final ValueChanged<String> onVerify;
  final ValueChanged<String> onOpenBrowser;
  final void Function(String sourceName, SearchItem result) onPlay;
  final VoidCallback onClose;
  final ValueChanged<String>? onProbeVideo;
  final VoidCallback? onProbeAllVideo;
  final VoidCallback? onRetestAll;
  final VoidCallback? onBatchDownload;

  @override
  State<_SourceSheetView> createState() => _SourceSheetViewState();
}

class _SourceSheetViewState extends State<_SourceSheetView> {
  final _scrollController = ScrollController();
  final _display = <String, _SourceDisplay>{};
  final _headerKeys = <String, GlobalKey>{};
  bool _autoExpansionHandled = false;
  bool _showUnavailable = false;
  bool _cardView = GStorage.getSetting<bool>(SettingsKeys.sourceSheetCardView);
  static const _unavailableFoldKey = ValueKey('__unavailable_fold__');

  @override
  void initState() {
    super.initState();
    _autoExpandFirstResult();
  }

  @override
  void didUpdateWidget(covariant _SourceSheetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final names = widget.groups.map((group) => group.name).toSet();
    _display.removeWhere((name, _) => !names.contains(name));
    _headerKeys.removeWhere((name, _) => !names.contains(name));
    _autoExpandFirstResult();
  }

  void _autoExpandFirstResult() {
    final name = widget.firstResultSource;
    if (_autoExpansionHandled || name == null) return;
    _autoExpansionHandled = true;
    _display[name] = _SourceDisplay.preview;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _setDisplay(String name, _SourceDisplay display) {
    setState(() {
      _autoExpansionHandled = true;
      _display[name] = display;
    });
  }

  void _collapseFromFooter(String name) {
    final headerContext = _headerKeys[name]?.currentContext;
    if (headerContext != null) {
      // Anchor before shrinking, while the header is still laid out.
      Scrollable.ensureVisible(headerContext, alignment: 0);
    }
    _setDisplay(name, _SourceDisplay.collapsed);
  }

  Widget _animateSize(Widget child) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: _expandDuration,
          curve: _expandCurve,
          alignment: Alignment.topCenter,
          child: child,
        );

  @override
  Widget build(BuildContext context) {
    final pending = widget.groups.where((group) => group.isSearching).length;
    final resultCount = widget.groups
        .where((group) => group.hasResults)
        .fold(0, (sum, group) => sum + group.results.length);
    final shown = widget.groups.where((g) => !g.tier.isHidden).toList();
    final hidden = widget.groups.where((g) => g.tier.isHidden).toList();
    final playable = widget.groups.where((g) => g.tier.isPlayable).length;
    // Flat list: visible sources, the fold header, then (when open) the
    // greyed-out sources that returned nothing.
    final probeable = widget.groups.where((g) => g.canProbe).toList();
    final items = <({Key key, Widget Function() build})>[
      if (widget.onRetestAll != null ||
          (widget.onProbeAllVideo != null && probeable.isNotEmpty))
        (
          key: const ValueKey('__video_probe_bar__'),
          build: () => _buildProbeBar(probeable),
        ),
      for (final group in shown)
        (
          key: ValueKey(group.name),
          build: () => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _buildSourceGroup(group),
              ),
        ),
      if (hidden.isNotEmpty)
        (key: _unavailableFoldKey, build: () => _buildUnavailableFold(hidden)),
      if (hidden.isNotEmpty && _showUnavailable)
        for (final group in hidden)
          (
            key: ValueKey(group.name),
            build: () => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Opacity(
                    opacity: 0.5,
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.matrix(<double>[
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0.2126, 0.7152, 0.0722, 0, 0, //
                        0, 0, 0, 1, 0,
                      ]),
                      child: _buildSourceGroup(group),
                    ),
                  ),
                ),
          ),
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          MaterialBottomSheetHeader(
            title: '播放来源',
            description: pending > 0
                ? '测试中 ${widget.groups.length - pending}/${widget.groups.length} · 可用 $playable · $resultCount 个结果'
                : '可用 $playable/${widget.groups.length} 个来源 · $resultCount 个结果',
            compact: true,
            onClose: widget.onClose,
          ),
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              child: CustomScrollView(
                controller: _scrollController,
                slivers: [
                  if (_cardView)
                    ..._buildCardSlivers(probeable, shown, hidden)
                  else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    sliver: SliverList.builder(
                      itemCount: items.length,
                      findChildIndexCallback: (key) {
                        final index =
                            items.indexWhere((item) => item.key == key);
                        return index < 0 ? null : index;
                      },
                      itemBuilder: (context, index) => KeyedSubtree(
                        key: items[index].key,
                        child: items[index].build(),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: SafeArea(top: false, child: SizedBox(height: 24)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceGroup(_SourceSearchGroup group) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final display = _display[group.name] ?? _SourceDisplay.collapsed;
    final collapsed = display == _SourceDisplay.collapsed;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _expandDuration;

    void toggle() => _setDisplay(group.name,
        collapsed ? _SourceDisplay.preview : _SourceDisplay.collapsed);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: _headerKeys.putIfAbsent(group.name, GlobalKey.new),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  button: true,
                  expanded: !collapsed,
                  label:
                      '来源规则：${group.name}，${group.tier.label}，${group.statusLabel}',
                  onTap: toggle,
                  excludeSemantics: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: toggle,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                          child: Row(
                            children: [
                              SourceStatusDot(tier: group.tier),
                              const SizedBox(width: 10),
                              Flexible(
                                  child: Text(
                                group.name,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              )),
                              if (group.tier != SourceTier.testing) ...[
                                const SizedBox(width: 8),
                                SourceTierBadge(tier: group.tier),
                              ],
                              const Spacer(),
                              if (group.latencyMs != null) ...[
                                Icon(Icons.network_check_rounded,
                                    size: 14,
                                    color: group.tier.color(colors)),
                                const SizedBox(width: 3),
                                Text(
                                  formatLatency(group.latencyMs),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Text(
                                group.statusLabel,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(width: 8),
                              AnimatedRotation(
                                turns: collapsed ? 0 : 0.5,
                                duration: duration,
                                curve: _expandCurve,
                                child: Icon(Icons.expand_more_rounded,
                                    size: 20, color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _buildSourceMenu(group),
            ],
          ),
        ),
        if (group.video != null || group.canProbe) _buildVideoLine(group),
        if (!collapsed && group.keyword != widget.keyword)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              '检索词：${group.keyword}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        _animateSize(
          collapsed
              ? const SizedBox.shrink()
              : _buildSourceBody(group,
                  showAll: display == _SourceDisplay.expanded),
        ),
      ],
    );
  }

  Widget _buildSourceBody(_SourceSearchGroup group, {required bool showAll}) {
    if (!group.hasResults) {
      return SplitListRow(
        first: true,
        last: true,
        child: switch (group.status) {
          PluginSearchStatus.pending => _buildSearching(),
          PluginSearchStatus.success ||
          PluginSearchStatus.noResult =>
            GeneralEmptyState(
              icon: Icons.search_off_rounded,
              title: '没有找到匹配结果',
              compact: true,
              actions: [
                StateActionButton.tonal(
                  onPressed: () => widget.onSourceSearch(group.name),
                  text: '修改检索词',
                ),
                TextButton(
                  onPressed: () => widget.onSourceAliasSearch(group.name),
                  child: const Text('使用别名'),
                ),
              ],
            ),
          PluginSearchStatus.captcha =>
            _buildSourceIssue(group.name, requiresVerification: true),
          PluginSearchStatus.error =>
            _buildSourceIssue(group.name, requiresVerification: false),
        },
      );
    }

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final visibleCount = showAll ? group.results.length : 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < visibleCount; index++) ...[
          if (index > 0) const SizedBox(height: splitListRowGap),
          _buildResult(group, index),
        ],
        if (group.results.length > 1) ...[
          const SizedBox(height: splitListRowGap),
          SplitListRow(
            last: true,
            onTap: () => showAll
                ? _collapseFromFooter(group.name)
                : _setDisplay(group.name, _SourceDisplay.expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        showAll ? '收起全部条目' : '展开全部 ${group.results.length} 个结果',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelLarge
                            ?.copyWith(color: primary),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      showAll
                          ? Icons.unfold_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                      color: primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _toggleCardView() {
    setState(() => _cardView = !_cardView);
    GStorage.putSetting(SettingsKeys.sourceSheetCardView, _cardView);
  }

  /// Opens a source in the list view, with all of its results shown.
  void _openInList(String name) {
    setState(() {
      _cardView = false;
      _autoExpansionHandled = true;
      _display[name] = _SourceDisplay.expanded;
    });
    GStorage.putSetting(SettingsKeys.sourceSheetCardView, false);
  }

  static const _cardGrid = SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: 320,
    mainAxisExtent: 212,
    mainAxisSpacing: 12,
    crossAxisSpacing: 12,
  );

  List<Widget> _buildCardSlivers(List<_SourceSearchGroup> probeable,
      List<_SourceSearchGroup> shown, List<_SourceSearchGroup> hidden) {
    const pad = EdgeInsets.symmetric(horizontal: 24);
    return [
      if (widget.onRetestAll != null ||
          (widget.onProbeAllVideo != null && probeable.isNotEmpty))
        SliverPadding(
          padding: pad,
          sliver: SliverToBoxAdapter(child: _buildProbeBar(probeable)),
        ),
      SliverPadding(
        padding: pad,
        sliver: SliverGrid.builder(
          gridDelegate: _cardGrid,
          itemCount: shown.length,
          itemBuilder: (context, index) => KeyedSubtree(
            key: ValueKey(shown[index].name),
            child: _buildSourceCard(shown[index]),
          ),
        ),
      ),
      if (hidden.isNotEmpty)
        SliverPadding(
          padding: pad.copyWith(top: 12),
          sliver:
              SliverToBoxAdapter(child: _buildUnavailableFold(hidden)),
        ),
      if (hidden.isNotEmpty && _showUnavailable)
        SliverPadding(
          padding: pad,
          sliver: SliverGrid.builder(
            gridDelegate: _cardGrid,
            itemCount: hidden.length,
            itemBuilder: (context, index) => KeyedSubtree(
              key: ValueKey(hidden[index].name),
              child: Opacity(
                opacity: 0.5,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix(<double>[
                    0.2126, 0.7152, 0.0722, 0, 0, //
                    0.2126, 0.7152, 0.0722, 0, 0, //
                    0.2126, 0.7152, 0.0722, 0, 0, //
                    0, 0, 0, 1, 0,
                  ]),
                  child: _buildSourceCard(hidden[index]),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  /// One source as a card: name, grade, speed, and its results to play.
  Widget _buildSourceCard(_SourceSearchGroup group) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.labelSmall
        ?.copyWith(color: colors.onSurfaceVariant);
    final tabular = small?.copyWith(
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    final video = group.video;
    final tierColor = group.tier.color(colors);

    final Widget videoLine;
    if (video == null) {
      videoLine = Text(group.canProbe ? '视频未测速' : '', style: small);
    } else if (video.isRunning) {
      videoLine = Row(children: [
        SizedBox(
          width: 11,
          height: 11,
          child: CircularProgressIndicator(
              strokeWidth: 1.5, color: colors.primary),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text('测速：${video.stageLabel}…',
              overflow: TextOverflow.ellipsis, style: small),
        ),
      ]);
    } else if (video.stage == VideoProbeStage.failed) {
      videoLine = Text('视频失败：${video.error ?? '未知原因'}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: small?.copyWith(color: colors.error));
    } else {
      videoLine = Text(
        [
          if (video.bytesPerSecond != null) formatSpeed(video.bytesPerSecond),
          if (video.startupMs != null) '起播 ${formatLatency(video.startupMs)}',
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tabular?.copyWith(color: tierColor, fontWeight: FontWeight.w600),
      );
    }

    final Widget body;
    if (group.hasResults) {
      final more = group.results.length - 2;
      body = Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < group.results.length && i < 2; i++)
            _buildCardResult(group, group.results[i]),
          if (more > 0)
            Align(
              alignment: Alignment.centerRight,
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => _openInList(group.name),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text('还有 $more 个结果',
                      style: small?.copyWith(color: colors.primary)),
                ),
              ),
            ),
        ],
      );
    } else {
      final (String label, String? action, VoidCallback? onAction) =
          switch (group.status) {
        PluginSearchStatus.pending => ('正在检索…', null, null),
        PluginSearchStatus.captcha => (
            '需要网站验证',
            '进行验证',
            () => widget.onVerify(group.name),
          ),
        PluginSearchStatus.error => (
            '检索失败',
            '重试',
            () => widget.onRetry(group.name),
          ),
        _ => (
            '没有找到匹配结果',
            '修改检索词',
            () => widget.onSourceSearch(group.name),
          ),
      };
      body = Row(
        children: [
          if (group.isSearching) ...[
            const LoadingIndicator(size: 16, semanticsLabel: '正在检索'),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: colors.onSurfaceVariant)),
          ),
          if (action != null)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: onAction,
              child: Text(action),
            ),
        ],
      );
    }

    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SourceStatusDot(tier: group.tier),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    group.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                _buildSourceMenu(group),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Row(
                children: [
                  if (group.tier != SourceTier.testing) ...[
                    SourceTierBadge(tier: group.tier),
                    const SizedBox(width: 8),
                  ],
                  const Spacer(),
                  if (group.latencyMs != null) ...[
                    Icon(Icons.network_check_rounded,
                        size: 13, color: tierColor),
                    const SizedBox(width: 3),
                    Text(formatLatency(group.latencyMs), style: tabular),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Row(
                children: [
                  Expanded(child: videoLine),
                  if (widget.onProbeVideo != null &&
                      group.canProbe &&
                      !(video?.isRunning ?? false))
                    InkWell(
                      onTap: () => widget.onProbeVideo!(group.name),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 2),
                        child: Text(video == null ? '测速' : '重测',
                            style: small?.copyWith(color: colors.primary)),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6, right: 10),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardResult(_SourceSearchGroup group, SearchItem result) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Semantics(
        button: true,
        label: '播放 ${result.name}，来源 ${group.name}',
        excludeSemantics: true,
        child: Material(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => widget.onPlay(group.name, result),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      result.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Icon(Icons.play_arrow_rounded,
                      size: 20, color: colors.primary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProbeBar(List<_SourceSearchGroup> probeable) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tested = probeable.where((g) => g.video?.grade != null).length;
    final running = probeable.any((g) => g.video?.isRunning ?? false);
    final searching = widget.groups.any((g) => g.isSearching);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(Icons.speed_rounded, size: 18, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              searching
                  ? '正在测试来源…'
                  : running
                      ? '视频测速中… 已测 $tested/${probeable.length} · 按下载速度排序'
                      : '已按视频下载速度排序 · 已测 $tested/${probeable.length}',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          IconButton(
            tooltip: _cardView ? '切换为列表' : '切换为卡片',
            onPressed: _toggleCardView,
            icon: Icon(
              _cardView ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 20,
            ),
          ),
          if (widget.onBatchDownload != null)
            IconButton(
              tooltip: '批量下载',
              onPressed:
                  probeable.isEmpty ? null : widget.onBatchDownload,
              icon: const Icon(Icons.download_rounded, size: 20),
            ),
          if (widget.onRetestAll != null)
            TextButton.icon(
              onPressed: searching ? null : widget.onRetestAll,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重新测试全部'),
            )
          else
            TextButton(
              onPressed: running ? null : widget.onProbeAllVideo,
              child: Text(tested == 0 ? '全部测速' : '重新全部测速'),
            ),
        ],
      ),
    );
  }

  /// "▶ 起播 2.1 s · 4.3 MB/s · 12× 实时" under a source's header.
  Widget _buildVideoLine(_SourceSearchGroup group) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final video = group.video;
    final style =
        theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant);
    final List<Widget> children;
    if (video == null) {
      children = [
        Icon(Icons.smart_display_outlined, size: 14, color: colors.outline),
        const SizedBox(width: 6),
        Text('视频未测速', style: style),
        if (widget.onProbeVideo != null) ...[
          const SizedBox(width: 4),
          InkWell(
            onTap: () => widget.onProbeVideo!(group.name),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Text('测速',
                  style: style?.copyWith(color: colors.primary)),
            ),
          ),
        ],
      ];
    } else if (video.isRunning) {
      children = [
        SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
              strokeWidth: 1.6, color: colors.primary),
        ),
        const SizedBox(width: 6),
        Text('视频测速：${video.stageLabel}…', style: style),
      ];
    } else if (video.stage == VideoProbeStage.failed) {
      children = [
        Icon(Icons.error_outline_rounded, size: 14, color: colors.error),
        const SizedBox(width: 6),
        Text('视频载入失败：${video.error ?? '未知原因'}',
            style: style?.copyWith(color: colors.error)),
      ];
    } else {
      final grade = video.grade!;
      final color = group.tier.color(colors);
      children = [
        Icon(Icons.smart_display_rounded, size: 14, color: color),
        const SizedBox(width: 6),
        Text('视频${grade.label}',
            style: style?.copyWith(color: color, fontWeight: FontWeight.w600)),
        Flexible(
          child: Text(
            [
              '',
              if (video.startupMs != null)
                '起播 ${formatLatency(video.startupMs)}',
              if (video.bytesPerSecond != null)
                formatSpeed(video.bytesPerSecond),
              if (video.realtimeFactor != null)
                '${video.realtimeFactor!.toStringAsFixed(video.realtimeFactor! >= 10 ? 0 : 1)}× 实时',
            ].join(' · '),
            overflow: TextOverflow.ellipsis,
            style: style?.copyWith(
              fontFeatures: const [ui.FontFeature.tabularFigures()],
            ),
          ),
        ),
      ];
    }
    if (video != null && !video.isRunning && widget.onProbeVideo != null) {
      children.addAll([
        const SizedBox(width: 6),
        InkWell(
          onTap: () => widget.onProbeVideo!(group.name),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.refresh_rounded, size: 13, color: colors.primary),
                const SizedBox(width: 2),
                Text('重测', style: style?.copyWith(color: colors.primary)),
              ],
            ),
          ),
        ),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 12, 6),
      child: Row(children: children),
    );
  }

  Widget _buildUnavailableFold(List<_SourceSearchGroup> hidden) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _expandDuration;
    final failed =
        hidden.where((g) => g.status == PluginSearchStatus.error).length;
    final empty = hidden.length - failed;
    final parts = [
      if (empty > 0) '$empty 个无结果',
      if (failed > 0) '$failed 个连接失败',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Semantics(
        button: true,
        expanded: _showUnavailable,
        label: '无结果或不可用的来源，${hidden.length} 个',
        excludeSemantics: true,
        child: Material(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => setState(() => _showUnavailable = !_showUnavailable),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    Icon(Icons.visibility_off_outlined,
                        size: 18, color: colors.outline),
                    const SizedBox(width: 10),
                    Text(
                      '无结果 / 不可用（${hidden.length}）',
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: colors.outline),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        parts,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: colors.outline),
                      ),
                    ),
                    Text(
                      _showUnavailable ? '收起' : '展开',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: colors.outline),
                    ),
                    AnimatedRotation(
                      turns: _showUnavailable ? 0.5 : 0,
                      duration: duration,
                      curve: _expandCurve,
                      child: Icon(Icons.expand_more_rounded,
                          size: 20, color: colors.outline),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSourceMenu(_SourceSearchGroup group) => TooltipVisibility(
        visible: false,
        child: KazumiMenuButton(
          animated: true,
          builder: (context, toggle) => IconButton(
            tooltip: '${group.name} 的更多操作',
            icon: const Icon(Icons.more_horiz_rounded, size: 20),
            onPressed: toggle,
          ),
          menuChildren: [
            KazumiMenuItem(
              label: '修改此来源的检索词',
              onPressed: () => widget.onSourceSearch(group.name),
            ),
            KazumiMenuItem(
              label: '使用别名检索此来源',
              onPressed: () => widget.onSourceAliasSearch(group.name),
            ),
            if (widget.onProbeVideo != null && group.canProbe)
              KazumiMenuItem(
                label: group.video == null ? '测试视频载入速度' : '重新测试视频载入速度',
                onPressed: () => widget.onProbeVideo!(group.name),
              ),
            KazumiMenuItem(
              label: '重新检索此来源',
              onPressed: () => widget.onRetry(group.name),
            ),
            KazumiMenuItem(
              label: '在浏览器中打开',
              onPressed: () => widget.onOpenBrowser(group.name),
            ),
          ],
        ),
      );

  Widget _buildResult(_SourceSearchGroup group, int index) {
    final theme = Theme.of(context);
    final result = group.results[index];
    return SplitListRow(
      first: index == 0,
      last: group.results.length == 1,
      onTap: () => widget.onPlay(group.name, result),
      child: Semantics(
        button: true,
        label: '播放 ${result.name}，来源 ${group.name}',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(result.name,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.onSurface,
                      )),
                ),
                const SizedBox(width: 16),
                Icon(Icons.play_arrow_rounded,
                    color: theme.colorScheme.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearching() => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              const LoadingIndicator(size: 20, semanticsLabel: '正在检索'),
              const SizedBox(width: 12),
              Expanded(
                  child: Text('正在检索…',
                      style: Theme.of(context).textTheme.bodyMedium)),
            ],
          ),
        ),
      );

  Widget _buildSourceIssue(String sourceName,
      {required bool requiresVerification}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, title, hint, action, onAction) = requiresVerification
        ? (
            Icons.verified_user_outlined,
            '需要验证',
            '完成网站验证后继续检索。',
            '进行验证',
            () => widget.onVerify(sourceName),
          )
        : (
            Icons.error_outline_rounded,
            '检索失败',
            '可以重试，或打开网站检查是否可用。',
            '重试',
            () => widget.onRetry(sourceName),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  icon,
                  size: 20,
                  color: requiresVerification
                      ? colors.onSurfaceVariant
                      : colors.error,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        )),
                    const SizedBox(height: 2),
                    Text(hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        )),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.tonal(onPressed: onAction, child: Text(action)),
              TextButton(
                onPressed: () => widget.onOpenBrowser(sourceName),
                child: const Text('打开网站'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
