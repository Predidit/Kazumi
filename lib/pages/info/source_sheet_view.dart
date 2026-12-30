part of 'source_sheet.dart';

const _expandDuration = Duration(milliseconds: 250);
const _expandCurve = Curves.easeInOutCubic;

class _SourceSearchGroup {
  const _SourceSearchGroup({
    required this.name,
    required this.keyword,
    required this.status,
    required this.results,
  });

  final String name;
  final String keyword;
  final PluginSearchStatus status;
  final List<SearchItem> results;

  ProbeTarget get target =>
      (name: name, keyword: keyword, src: results.first.src);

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
    required this.pluginFor,
    required this.onPlay,
    required this.onClose,
  });

  final String keyword;
  final List<_SourceSearchGroup> groups;
  final String? firstResultSource;
  final ValueChanged<String> onSourceSearch;
  final ValueChanged<String> onSourceAliasSearch;
  final ValueChanged<String> onRetry;
  final ValueChanged<String> onVerify;
  final ValueChanged<String> onOpenBrowser;
  final Plugin Function(String) pluginFor;
  final void Function(String sourceName, SearchItem result, String? testedPage)
      onPlay;
  final VoidCallback onClose;

  @override
  State<_SourceSheetView> createState() => _SourceSheetViewState();
}

class _SourceSheetViewState extends State<_SourceSheetView>
    with WidgetsBindingObserver {
  NetworkTransport _network = NetworkTransport.other;
  ProbeMode get _currentMode => Platform.isAndroid
      ? SourceProbePreferences.read().forNetwork(_network)
      : ProbeMode.manual;

  void _onNetworkChanged() {
    final next = MeteredNetworkService.transport.value;
    if (!mounted || _network == next) return;
    _network = next;
    _probes.changeNetwork(_currentMode);
  }

  Future<void> _editProbeSettings() async {
    await SourceProbePreferences.edit();
    if (!mounted) return;
    final selected = _currentMode;
    if (_probes.mode != selected) _probes.changeMode(selected);
  }

  late final _probes = SourceProbeQueue(
    (key) => SourceProbe.forResult(widget.pluginFor(key.name), key.src),
    () {
      if (mounted) setState(() {});
    },
    mode: _currentMode,
  );

  void _syncProbes() {
    if (!Platform.isAndroid) return;
    _probes.sync(widget.groups.where((g) => g.hasResults).map((g) => g.target));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _probes.stop();
    }
  }

  final _scrollController = ScrollController();
  final _display = <String, _SourceDisplay>{};
  final _headerKeys = <String, GlobalKey>{};
  bool _autoExpansionHandled = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      _network = MeteredNetworkService.transport.value;
      MeteredNetworkService.transport.addListener(_onNetworkChanged);
      WidgetsBinding.instance.addObserver(this);
    }
    _syncProbes();
    _autoExpandFirstResult();
  }

  @override
  void didUpdateWidget(covariant _SourceSheetView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncProbes();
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
    if (Platform.isAndroid) {
      MeteredNetworkService.transport.removeListener(_onNetworkChanged);
      WidgetsBinding.instance.removeObserver(this);
    }
    _probes.dispose();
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

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          MaterialBottomSheetHeader(
            title: '播放来源',
            description: pending > 0
                ? '检索中 ${widget.groups.length - pending}/${widget.groups.length} · $resultCount 个结果'
                : '${widget.groups.length} 个来源 · $resultCount 个结果',
            compact: true,
            onClose: () {
              _probes.stop();
              widget.onClose();
            },
          ),
          if (Platform.isAndroid && (pending > 0 || _probes.length > 0))
            _buildProbeBar(pending),
          Expanded(
            child: Scrollbar(
              controller: _scrollController,
              child: CustomScrollView(
                controller: _scrollController,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    sliver: SliverList.builder(
                      itemCount: widget.groups.length,
                      findChildIndexCallback: (key) {
                        final index = widget.groups
                            .indexWhere((group) => ValueKey(group.name) == key);
                        return index < 0 ? null : index;
                      },
                      itemBuilder: (context, index) {
                        final group = widget.groups[index];
                        return Padding(
                          key: ValueKey(group.name),
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildSourceGroup(group),
                        );
                      },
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

  Widget _measureAllMenu() {
    final network = _network;
    return KazumiMenuButton(
      enabled: _probes.length > 0,
      builder: (context, toggle) => TextButton.icon(
        icon: const Icon(Icons.speed_rounded, size: 18),
        label: const Text('测全部'),
        onPressed: toggle,
      ),
      menuChildren: [
        for (final mode in [ProbeMode.standard, ProbeMode.batch])
          KazumiMenuItem(
            label: mode == ProbeMode.batch
                ? '仅本次 · 同时测 8 个源（高流量）'
                : '仅本次 · 同时测 2 个源',
            onPressed: () {
              if (mounted && network == _network && !_probes.mode.automatic) {
                _probes.restart(once: mode);
              }
            },
          ),
      ],
    );
  }

  Widget _buildProbeBar(int pending) {
    final theme = Theme.of(context);
    final manual = !_probes.mode.automatic;
    final running = _probes.busy || (!manual && !_probes.paused && pending > 0);
    final offline = _network == NetworkTransport.offline;
    final progress = !running && _probes.measured == 0
        ? '尚未测速'
        : '已测 ${_probes.measured}/${_probes.length} · 成功 ${_probes.ready}';
    final hint = switch (_network) {
      NetworkTransport.wifi => 'Wi-Fi · ${_probes.mode.label}',
      NetworkTransport.mobile => '移动数据 · ${_probes.mode.label}',
      NetworkTransport.offline => '网络已断开',
      _ => '手动测速',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _editProbeSettings,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(hint),
                  ),
                ),
              ),
              if (!offline)
                if (manual && !running)
                  _measureAllMenu()
                else
                  TextButton.icon(
                    icon: Icon(running ? Icons.stop_circle_outlined
                        : Icons.refresh_rounded, size: 18),
                    label: Text(running ? '停止' : '重测'),
                    onPressed: running ? _probes.stop : () => _probes.restart(),
                  ),
            ],
          ),
          if (!offline)
            Text('静音测首帧 · $progress'
                '${_probes.queued > 0 ? " · ${_probes.queued} 个排队" : ""}',
                style: theme.textTheme.labelLarge),
          Text('每源首条结果的第 1 集 · 消耗流量',
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildProbeStatus(ProbeState probe) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, color) = switch (probe.phase) {
      ProbePhase.ready => (Icons.check_circle_outline_rounded,
          theme.brightness == Brightness.dark
              ? const Color(0xff8eddb0) : const Color(0xff14663e)),
      ProbePhase.failed => (Icons.error_outline_rounded, colors.error),
      ProbePhase.stopped => (Icons.stop_circle_outlined, colors.onSurfaceVariant),
      ProbePhase.idle || ProbePhase.queued => (Icons.schedule_rounded, colors.onSurfaceVariant),
      _ => (Icons.speed_rounded, colors.primary),
    };
    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        Expanded(
          child: Text(probe.label,
              style: theme.textTheme.labelMedium?.copyWith(color: color)),
        ),
      ],
    );
  }

  Widget _buildSourceGroup(_SourceSearchGroup group) {
    final probe = group.hasResults ? _probes[group.target] : null;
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
                  label: '来源规则：${group.name}，${group.statusLabel}'
                      '${probe == null ? "" : "，首条结果 ${probe.label}"}',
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                      child: Text(
                                    group.name,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  )),
                                  const SizedBox(width: 8),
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
                              if (probe != null && probe.phase != ProbePhase.idle) ...[
                                const SizedBox(height: 4),
                                _buildProbeStatus(probe),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (probe != null && !_probes.mode.automatic &&
                  probe.finished && _network != NetworkTransport.offline)
                TextButton(
                  onPressed: () => _probes.startOne(group.target),
                  child: Text(probe.phase == ProbePhase.ready ||
                      probe.phase == ProbePhase.failed ? '重测' : '测速'),
                ),
              _buildSourceMenu(group),
            ],
          ),
        ),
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
      onTap: () {
        final page = index == 0
            ? _probes[group.target]?.freshPage(DateTime.now())
            : null;
        _probes.stop();
        widget.onPlay(group.name, result, page);
      },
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
