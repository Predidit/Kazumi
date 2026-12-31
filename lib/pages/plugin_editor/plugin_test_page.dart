import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/error_widget.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/two_pane_layout.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/plugin_editor/rule_management_widgets.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/utils/keyboard.dart';

enum _TestStage { response, results, roads }

enum _StageStatus { idle, running, done, failed }

class PluginTestPage extends StatefulWidget {
  const PluginTestPage({
    super.key,
    required this.plugin,
  });

  final Plugin plugin;

  @override
  State<PluginTestPage> createState() => _PluginTestPageState();
}

class _PluginTestPageState extends State<PluginTestPage> {
  late final Plugin plugin;
  final testKeywordController = TextEditingController();

  String searchRaw = "";
  String chapterRaw = "";
  PluginSearchResponse? searchRes;
  List<Road>? chapters;
  bool isTesting = false;
  bool _hasRun = false;
  int _runId = 0;
  String errorMsg = "";
  List<String> searchDiagnostics = [];
  List<String> chapterDiagnostics = [];
  final Map<int, String> _itemFragmentMap = {};
  int? _shownFragmentIndex;

  /// Defaults to the furthest stage reached.
  _TestStage? _pickedStage;
  int _roadIndex = 0;

  bool get _hasSearchRaw => searchRaw.isNotEmpty;

  bool get _hasSearchData => searchRes?.data.isNotEmpty ?? false;

  bool get _hasChapters => chapters?.isNotEmpty ?? false;

  bool get _needChapterParse =>
      plugin.chapterMode == RuleMode.api || plugin.chapterRoads.isNotEmpty;

  CancelToken? _testCancelToken;

  @override
  void initState() {
    super.initState();
    plugin = widget.plugin;
    testKeywordController.addListener(
        () => errorMsg.isNotEmpty ? setState(() => errorMsg = "") : null);
  }

  @override
  void dispose() {
    _testCancelToken?.cancel();
    testKeywordController.dispose();
    super.dispose();
  }

  void _resetState() => setState(() {
        _runId++;
        isTesting = false;
        _hasRun = false;
        _testCancelToken?.cancel();
        _testCancelToken = null;
        searchRaw = "";
        chapterRaw = "";
        searchRes = null;
        chapters = null;
        errorMsg = "";
        searchDiagnostics = [];
        chapterDiagnostics = [];
        _itemFragmentMap.clear();
        _shownFragmentIndex = null;
        _pickedStage = null;
        _roadIndex = 0;
      });

  void _toggleFragment(int index) => setState(
      () => _shownFragmentIndex = _shownFragmentIndex == index ? null : index);

  Future<void> _startTest() async {
    if (isTesting) return;
    final keyword = testKeywordController.text.trim();
    if (keyword.isEmpty) {
      setState(() => errorMsg = '请输入番剧名称');
      return;
    }
    _resetState();
    // Ignore late responses when cancellation is not honored.
    final runId = _runId;
    final cancelToken = _testCancelToken = CancelToken();
    setState(() {
      isTesting = true;
      _hasRun = true;
    });
    try {
      final searchTrace =
          await plugin.traceSearch(keyword, cancelToken: cancelToken);
      if (!mounted || runId != _runId) return;
      setState(() {
        searchRaw = searchTrace.rawResponse;
        searchRes = searchTrace.response;
        searchDiagnostics = searchTrace.diagnostics;
        _itemFragmentMap.addAll(searchTrace.matchedFragments.asMap());
      });
      if (_hasSearchData && _needChapterParse) {
        final firstItem = searchRes!.data.first;
        if (firstItem.src.isNotEmpty) {
          final chapterTrace = await plugin.traceChapters(firstItem.src,
              cancelToken: cancelToken);
          if (!mounted || runId != _runId) return;
          setState(() {
            chapterRaw = chapterTrace.rawResponse;
            chapters = chapterTrace.roads;
            chapterDiagnostics = chapterTrace.diagnostics;
          });
        }
      }
    } catch (error, stack) {
      if (!mounted || runId != _runId) return;
      KazumiLogger()
          .e('PluginTest: test failed', error: error, stackTrace: stack);
      setState(() => errorMsg = error.toString());
    } finally {
      if (mounted && runId == _runId) setState(() => isTesting = false);
    }
  }

  _StageStatus _statusOf(_TestStage stage) {
    final (done, reached) = switch (stage) {
      _TestStage.response => (_hasSearchRaw, true),
      _TestStage.results => (_hasSearchData, _hasSearchRaw),
      _TestStage.roads => (_hasChapters, _hasSearchData && _needChapterParse),
    };
    if (done) return _StageStatus.done;
    if (!_hasRun || !reached) return _StageStatus.idle;
    return isTesting ? _StageStatus.running : _StageStatus.failed;
  }

  _TestStage get _stage =>
      _pickedStage ??
      _TestStage.values.lastWhere(
        (stage) => _statusOf(stage) != _StageStatus.idle,
        orElse: () => _TestStage.response,
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final twoPane = TwoPaneLayout.fits(constraints);
          final controls = [
            SettingsLargeAppBar(
              title: '测试规则',
              subtitle: [
                if (plugin.name.isNotEmpty) plugin.name,
                if (plugin.baseUrl.isNotEmpty) ruleHostOf(plugin.baseUrl),
              ].join(' · '),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 24,
                  children: [
                    _buildKeywordField(),
                    if (twoPane || _hasRun) _buildStages(vertical: twoPane),
                  ],
                ),
              ),
            ),
          ];
          if (!twoPane) {
            return Scaffold(
              body: CustomScrollView(slivers: [
                ...controls,
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  sliver: _buildDetail(),
                ),
              ]),
            );
          }
          return TwoPaneLayout(
            leading: CustomScrollView(slivers: controls),
            detail: CustomScrollView(
              key: ValueKey(_stage),
              slivers: [
                SliverLayoutBuilder(
                  builder: (context, pane) => SliverPadding(
                    padding: EdgeInsets.symmetric(
                      horizontal:
                          math.max(16, (pane.crossAxisExtent - 760) / 2),
                    ).copyWith(top: 16, bottom: 32),
                    sliver: _buildDetail(),
                  ),
                ),
              ],
            ),
          );
        },
      );

  Widget _buildKeywordField() {
    final colors = Theme.of(context).colorScheme;
    return SearchBar(
      controller: testKeywordController,
      readOnly: isTesting,
      hintText: '番剧名称',
      elevation: const WidgetStatePropertyAll(0),
      constraints: const BoxConstraints(minHeight: 64),
      padding: const WidgetStatePropertyAll(
          EdgeInsetsDirectional.only(start: 20, end: 8)),
      textInputAction: TextInputAction.search,
      onTap: reopenKeyboard,
      onSubmitted: (_) => _startTest(),
      leading: const Icon(Icons.search_rounded),
      // The search bar tints icons without a color.
      trailing: [
        isTesting
            ? IconButton.filledTonal(
                tooltip: '停止测试',
                style: IconButton.styleFrom(fixedSize: const Size(64, 48)),
                onPressed: _resetState,
                icon: Icon(Icons.stop_rounded,
                    color: colors.onSecondaryContainer),
              )
            : IconButton.filled(
                tooltip: '开始测试',
                style: IconButton.styleFrom(fixedSize: const Size(64, 48)),
                onPressed: _startTest,
                icon: Icon(Icons.play_arrow_rounded, color: colors.onPrimary),
              ),
      ],
    );
  }

  Widget _buildStages({required bool vertical}) {
    final episodes =
        chapters?.fold(0, (count, road) => count + road.data.length) ?? 0;
    final tiles = [
      for (final (stage, icon, value, label) in [
        (
          _TestStage.response,
          Icons.language_rounded,
          _hasSearchRaw ? _compactCount(searchRaw.length) : null,
          '响应字符'
        ),
        (
          _TestStage.results,
          Icons.format_list_bulleted_rounded,
          _hasSearchRaw ? '${searchRes?.data.length ?? 0}' : null,
          '搜索结果'
        ),
        (
          _TestStage.roads,
          Icons.video_library_rounded,
          chapters == null ? null : '${chapters!.length}',
          episodes > 0
              ? '线路 · $episodes 集'
              : _needChapterParse
                  ? '播放线路'
                  : '无需解析线路'
        ),
      ])
        _StageTile(
          icon: icon,
          value: value,
          label: label,
          status: _statusOf(stage),
          selected: _hasRun && _stage == stage,
          vertical: vertical,
          first: stage == _TestStage.values.first,
          last: stage == _TestStage.values.last,
          onTap: _hasRun ? () => setState(() => _pickedStage = stage) : null,
        ),
    ];
    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: splitListRowGap,
        children: tiles,
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: splitListRowGap,
        children: [for (final tile in tiles) Expanded(child: tile)],
      ),
    );
  }

  static String _compactCount(int count) => count < 1000
      ? '$count'
      : '${(count / 1000).toStringAsFixed(count < 10000 ? 1 : 0)}K';

  Widget _buildDetail() {
    if (errorMsg.isNotEmpty && !isTesting) return _fill(_buildError());
    if (!_hasRun) {
      return _fill(const GeneralEmptyState(
        icon: Icons.science_rounded,
        title: '输入番剧名称开始测试',
      ));
    }
    return switch (_statusOf(_stage)) {
      _StageStatus.running =>
        _fill(const Center(child: LoadingIndicator(size: 64))),
      _StageStatus.idle => _fill(GeneralEmptyState(
          icon: Icons.hourglass_empty_rounded,
          title: _stage == _TestStage.roads && !_needChapterParse
              ? '未填写选集规则'
              : '等待上一步完成',
        )),
      _StageStatus.failed => SliverList.list(children: [
          GeneralEmptyState(
            icon: Icons.search_off_rounded,
            title: switch (_stage) {
              _TestStage.response => '没有收到响应',
              _TestStage.results => '没有解析到结果',
              _TestStage.roads => '没有解析到线路',
            },
          ),
          _buildDiagnostics(_stage == _TestStage.roads
              ? chapterDiagnostics
              : searchDiagnostics),
        ]),
      _StageStatus.done => switch (_stage) {
          _TestStage.response => _buildResponses(),
          _TestStage.results => _buildResults(),
          _TestStage.roads => _buildRoads(),
        },
    };
  }

  static Widget _fill(Widget child) =>
      SliverFillRemaining(hasScrollBody: false, child: child);

  Widget _buildResponses() => SliverList.list(children: [
        _CodePanel(
          title: '搜索响应',
          code: _formattedRaw(searchRaw,
              isJson: plugin.searchMode == RuleMode.api),
        ),
        if (chapterRaw.isNotEmpty) ...[
          const SizedBox(height: 8),
          _CodePanel(
            title: '选集响应',
            code: _formattedRaw(chapterRaw,
                isJson: plugin.chapterMode == RuleMode.api),
          ),
        ],
      ]);

  Widget _buildResults() {
    final items = searchRes!.data;
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(child: _buildDiagnostics(searchDiagnostics)),
      SliverList.separated(
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: splitListRowGap),
        itemBuilder: (context, index) => SplitListRow(
          first: index == 0,
          last: index == items.length - 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildLinkRow(
                title: items[index].name,
                url: items[index].src,
                trailing: IconButton(
                  onPressed: isTesting ? null : () => _toggleFragment(index),
                  isSelected: _shownFragmentIndex == index,
                  icon: const Icon(Icons.code_rounded),
                  tooltip: _shownFragmentIndex == index ? '隐藏匹配片段' : '查看匹配片段',
                ),
              ),
              if (_shownFragmentIndex == index)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: _CodePanel(
                    title: '匹配片段',
                    code: _itemFragmentMap[index] ?? '无匹配片段',
                    height: 200,
                  ),
                ),
            ],
          ),
        ),
      ),
    ]);
  }

  Widget _buildRoads() {
    final roads = chapters!;
    final road = roads[_roadIndex];
    return SliverMainAxisGroup(slivers: [
      SliverToBoxAdapter(child: _buildDiagnostics(chapterDiagnostics)),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (index, road) in roads.indexed)
              ChoiceChip(
                label: Text('${road.name} · ${road.data.length}'),
                selected: index == _roadIndex,
                onSelected: (_) => setState(() => _roadIndex = index),
              ),
          ]),
        ),
      ),
      SliverList.separated(
        itemCount: road.identifier.length,
        separatorBuilder: (_, _) => const SizedBox(height: splitListRowGap),
        itemBuilder: (context, index) => SplitListRow(
          first: index == 0,
          last: index == road.identifier.length - 1,
          child: _buildLinkRow(
            title: road.identifier[index],
            url: index < road.data.length ? road.data[index] : '',
          ),
        ),
      ),
    ]);
  }

  Widget _buildLinkRow({
    required String title,
    required String url,
    Widget? trailing,
  }) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding:
          EdgeInsetsDirectional.fromSTEB(16, 12, trailing == null ? 16 : 4, 12),
      child: Row(spacing: 12, children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style:
                      text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              SelectableText(url,
                  style:
                      text.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
        if (trailing != null) trailing,
      ]),
    );
  }

  Widget _buildError() => _hasRun
      ? GeneralErrorWidget(
          title: '测试未通过',
          errMsg: errorMsg,
          onRetry: _startTest,
        )
      : GeneralEmptyState(icon: Icons.edit_rounded, title: errorMsg);

  Widget _buildDiagnostics(List<String> diagnostics) {
    if (diagnostics.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            '跳过 ${diagnostics.length} 个节点',
            style: text.titleSmall?.copyWith(color: colors.onErrorContainer),
          ),
          for (final message in diagnostics)
            SelectableText(
              message,
              style: text.bodySmall?.copyWith(color: colors.onErrorContainer),
            ),
        ],
      ),
    );
  }

  String _formattedRaw(String raw, {required bool isJson}) {
    if (!isJson) return raw;
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
    } catch (_) {
      return raw;
    }
  }
}

class _StageTile extends StatelessWidget {
  const _StageTile({
    required this.icon,
    required this.value,
    required this.label,
    required this.status,
    required this.selected,
    required this.vertical,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final IconData icon;
  final String? value;
  final String label;
  final _StageStatus status;
  final bool selected;
  final bool vertical;
  final bool first;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final failed = status == _StageStatus.failed;
    final (restBg, restFg) = failed
        ? (colors.errorContainer, colors.onErrorContainer)
        : (colors.surfaceContainer, colors.onSurface);
    final (selectedBg, selectedFg) = failed
        ? (colors.errorContainer, colors.onErrorContainer)
        : (colors.tertiaryContainer, colors.onTertiaryContainer);
    final foreground = selected ? selectedFg : restFg;
    final figure = SizedBox(
      height: MediaQuery.textScalerOf(context).scale(40),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: switch (value) {
          _ when status == _StageStatus.running =>
            const LoadingIndicator(size: 36),
          null => Icon(icon, size: 28, color: colors.onSurfaceVariant),
          final value => FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: (vertical ? text.headlineSmall : text.headlineLarge)
                    ?.copyWith(color: foreground, fontWeight: FontWeight.w700),
              ),
            ),
        },
      ),
    );
    final caption = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(label, style: text.labelLarge?.copyWith(color: foreground)),
    );
    return Semantics(
      selected: selected,
      child: SpringBuilder(
        value: selected ? 1 : 0,
        spring: ExpressiveMotion.fastSpatial,
        builder: (context, progress, child) {
          Radius radius(bool outer) => Radius.circular(
              math.max(0, (outer ? 16 : 4) * (1 - progress) + 28 * progress));
          return Material(
            animationDuration: Duration.zero,
            color: Color.lerp(restBg, selectedBg, progress.clamp(0.0, 1.0)),
            borderRadius: BorderRadius.only(
              topLeft: radius(first),
              topRight: radius(vertical ? first : last),
              bottomLeft: radius(vertical ? last : first),
              bottomRight: radius(last),
            ),
            clipBehavior: Clip.antiAlias,
            child: child,
          );
        },
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: vertical
                ? const EdgeInsets.symmetric(horizontal: 24, vertical: 20)
                : const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [figure, caption],
            ),
          ),
        ),
      ),
    );
  }
}

class _CodePanel extends StatefulWidget {
  const _CodePanel({
    required this.title,
    required this.code,
    this.height = 360,
  });

  final String title;
  final String code;
  final double height;

  @override
  State<_CodePanel> createState() => _CodePanelState();
}

class _CodePanelState extends State<_CodePanel> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.code));
      if (mounted) KazumiDialog.showToast(context: context, message: '已复制');
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '复制失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
            child: Row(children: [
              Expanded(child: Text(widget.title, style: text.titleSmall)),
              IconButton(
                tooltip: '复制${widget.title}',
                onPressed: _copy,
                icon: const Icon(Icons.copy_rounded, size: 20),
              ),
            ]),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.height),
            child: Scrollbar(
              controller: _scroll,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: SelectableText(widget.code,
                    style: text.bodySmall?.copyWith(fontFamily: 'monospace')),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
