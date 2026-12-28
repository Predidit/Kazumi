import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/drag_to_move_bar.dart';
import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/dialog/destructive_confirm_dialog.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/bean/widget/bangumi_mirror_error_widget.dart';
import 'package:kazumi/bean/widget/connected_button_group.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/search/search_controller.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/utils/date_time.dart';
import 'package:kazumi/utils/device.dart';
import 'package:kazumi/utils/keyboard.dart';
import 'package:kazumi/utils/search_parser.dart';

part 'search_filters.dart';
part 'search_widgets.dart';

const _searchFieldHeight = 56.0;

class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.controller,
    this.initialQuery = '',
  });

  final SearchPageController controller;
  final String initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _fieldGap = 8.0;

  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  final _scrolledUnder = ValueNotifier(false);
  Timer? _refineTimer;
  String? _submittedQuery;

  SearchPageController get _controller => widget.controller;
  bool get _hasSearched => _submittedQuery != null;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _controller.loadSearchHistories();
    if (widget.initialQuery.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(widget.initialQuery);
      });
    }
  }

  @override
  void dispose() {
    _refineTimer?.cancel();
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    _scrolledUnder.dispose();
    super.dispose();
  }

  void _writeInput(String value) {
    if (_input.text == value) return;
    _input.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  /// Query tokens in the field replace the matching filters.
  SearchFilterState _typedFilters() {
    final filters = _controller.filters;
    final typed = SearchParser(_input.text).toFilterState();
    if (typed.isIdSearch) return SearchFilterState(id: typed.id);
    final dated = typed.season.isNotEmpty || typed.dateRange != null;
    return filters.copyWith(
      id: '',
      keyword: typed.keyword,
      tags: {...filters.tags, ...typed.tags}.toList(),
      sort: typed.sort == 'heat' ? null : typed.sort,
      season: dated ? typed.season : filters.season,
      dateRange: dated ? typed.dateRange : filters.dateRange,
      rankRange: typed.rankRange ?? filters.rankRange,
      scoreRange: typed.scoreRange ?? filters.scoreRange,
      weekdays: typed.weekdays.isEmpty ? null : typed.weekdays,
    );
  }

  bool _hasFacets(SearchFilterState filters) =>
      filters.copyWith(sort: 'heat').hasAdvancedFilters;

  void _open(String query) => _search(SearchParser(query).toFilterState());

  void _edit(SearchFilterState filters) {
    _controller.setFilters(filters);
    _refineTimer?.cancel();
    _refineTimer = Timer(const Duration(milliseconds: 300), _applyFilters);
  }

  void _applyFilters() {
    var filters = _typedFilters();
    if (filters.isIdSearch) filters = _controller.filters.copyWith(id: '');
    if (filters.keyword.isEmpty && !_hasFacets(filters)) return _reset();
    _search(filters, type: _hasSearched ? 'refine' : 'init');
  }

  void _search(SearchFilterState filters, {String type = 'init'}) {
    _refineTimer?.cancel();
    final query = SearchParser.fromFilterState(filters);
    if (query.isEmpty) return _reset();
    if (type == 'init') _inputFocus.unfocus();
    _controller.setFilters(filters);
    _writeInput(filters.isIdSearch ? query : filters.keyword);
    setState(() => _submittedQuery = query);
    _controller.searchBangumi(query, type: type);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _reset() {
    _refineTimer?.cancel();
    _controller.setFilters(const SearchFilterState());
    _writeInput('');
    setState(() => _submittedQuery = null);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _onScroll() {
    _scrolledUnder.value = _scroll.position.extentBefore > 0;
    if (_scroll.position.extentAfter <= 360) _loadMore();
  }

  void _loadMore() {
    final query = _submittedQuery;
    if (query != null) _controller.searchBangumi(query);
  }

  Future<void> _showFacet(_Facet facet) async {
    _inputFocus.unfocus();
    final before = SearchParser.fromFilterState(_controller.filters);
    await showAdaptiveBottomSheet<void>(
      context: context,
      builder: (_) => _FacetSheet(controller: _controller, facet: facet),
    );
    if (!mounted) return;
    if (SearchParser.fromFilterState(_controller.filters) != before) {
      _applyFilters();
    }
  }

  Future<void> _imageSearch() async {
    _inputFocus.unfocus();
    final result = await context.pushNamed('/search/image');
    if (!mounted || result is! String || result.isEmpty) return;
    _open(result);
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDestructiveConfirmDialog(
      context,
      icon: Icons.delete_sweep_outlined,
      title: '清空搜索记录？',
      confirmLabel: '清空',
    );
    if (confirmed) await _controller.clearSearchHistory();
  }

  Widget _searchField({required bool raised}) {
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([_input, _scrolledUnder]),
      builder: (context, _) => SearchBar(
        controller: _input,
        focusNode: _inputFocus,
        autoFocus: widget.initialQuery.isEmpty,
        hintText: '搜索番剧',
        textInputAction: TextInputAction.search,
        constraints: const BoxConstraints(minHeight: _searchFieldHeight),
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(raised && _scrolledUnder.value
            ? colors.surfaceBright
            : colors.surfaceContainerHigh),
        padding:
            const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
        leading: IconButton(
          tooltip: '返回',
          style: _touchTarget,
          onPressed: () => Navigator.maybePop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        trailing: [
          if (_input.text.isNotEmpty || _hasSearched)
            IconButton(
              tooltip: '清空搜索',
              style: _touchTarget,
              onPressed: () {
                _reset();
                _inputFocus.requestFocus();
                reopenKeyboard();
              },
              icon: const Icon(Icons.close_rounded),
            ),
          IconButton(
            tooltip: '以图搜番',
            style: _touchTarget,
            onPressed: _imageSearch,
            icon: const Icon(Icons.image_search_rounded),
          ),
        ],
        onTap: reopenKeyboard,
        onSubmitted: (_) => _search(_typedFilters()),
      ),
    );
  }

  List<Widget> _historySlivers() {
    final histories = _controller.searchHistories.toList();
    if (histories.isEmpty) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: GeneralEmptyState(
            icon: Icons.history_rounded,
            title: '还没有搜索记录',
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: _ListHeader(
          title: '最近搜索',
          action: TextButton(
            onPressed: _clearHistory,
            child: const Text('清空'),
          ),
        ),
      ),
      SliverList.separated(
        itemCount: histories.length,
        separatorBuilder: (_, _) => const SizedBox(height: splitListRowGap),
        itemBuilder: (context, index) => SplitListRow(
          key: ValueKey(histories[index].key),
          first: index == 0,
          last: index == histories.length - 1,
          onTap: () => _open(histories[index].keyword),
          child: _HistoryTile(
            query: histories[index].keyword,
            onDelete: () => _controller.deleteSearchHistory(histories[index]),
          ),
        ),
      ),
    ];
  }

  List<Widget> _resultSlivers(double width) {
    final filters = _controller.filters;
    final allItems = _controller.bangumiList.toList();
    final hidden = {
      if (_controller.notShowWatchedBangumis)
        ..._controller.loadWatchedBangumiIds(),
      if (_controller.notShowAbandonedBangumis)
        ..._controller.loadAbandonedBangumiIds(),
    };
    final items = allItems.where((item) => !hidden.contains(item.id)).toList();
    final hiddenCount = allItems.length - items.length;
    final busy = _controller.isLoading;

    return [
      SliverToBoxAdapter(
        child: _ListHeader(
          title: '搜索结果',
          note: hiddenCount == 0 ? null : '已隐藏 $hiddenCount 部',
          action: filters.isIdSearch
              ? null
              : _SearchSortMenu(
                  value: filters.sort,
                  onChanged: (sort) => _edit(filters.copyWith(sort: sort)),
                ),
        ),
      ),
      if (items.isNotEmpty)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 200),
          builder: (_, opacity, grid) =>
              SliverOpacity(opacity: opacity, sliver: grid),
          child: _SearchResultGrid(items: items, width: width),
        )
      else
        SliverFillRemaining(
          hasScrollBody: false,
          child: busy
              ? Center(
                  child: LoadingIndicator(
                    size: width >= LayoutBreakpoint.compact['width']! ? 64 : 48,
                    semanticsLabel: '正在搜索',
                  ),
                )
              : _controller.isTimeOut
                  ? BangumiMirrorErrorWidget(
                      onRetry: () => _search(filters),
                    )
                  : _emptyState(filters, hiddenCount),
        ),
      if (items.isNotEmpty)
        SliverToBoxAdapter(
          child: SizedBox(
            height: 72,
            child: Center(
              child: busy
                  ? const LoadingIndicator()
                  : _controller.hasMoreSearchResults
                      ? TextButton(
                          onPressed: _loadMore,
                          child: const Text('加载更多'),
                        )
                      : null,
            ),
          ),
        ),
    ];
  }

  Widget _emptyState(SearchFilterState filters, int hiddenCount) =>
      hiddenCount > 0
          ? GeneralEmptyState(
              icon: Icons.visibility_off_rounded,
              title: '结果都被隐藏了',
              actions: [
                StateActionButton.tonal(
                  onPressed: () => _Facet.library.clear(_controller, _edit),
                  text: '显示全部',
                ),
              ],
            )
          : GeneralEmptyState(
              icon: Icons.search_off_rounded,
              title: '没有找到番剧',
              actions: [
                if (filters.keyword.isNotEmpty && _hasFacets(filters))
                  StateActionButton.tonal(
                    onPressed: () => _edit(SearchFilterState(
                      keyword: filters.keyword,
                      sort: filters.sort,
                    )),
                    text: '清除筛选',
                  ),
              ],
            );

  Widget _content({
    required EdgeInsets padding,
    required double width,
    Widget? leading,
  }) {
    return Observer(builder: (_) {
      final listed =
          _hasSearched ? _controller.bangumiList : _controller.searchHistories;
      return CustomScrollView(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          if (leading != null) SliverToBoxAdapter(child: leading),
          SliverPadding(
            padding: padding.copyWith(
              right: padding.right +
                  (_hasSearched
                      ? 0
                      : width - _SearchResultGrid.leadingWidth(width)),
              bottom: listed.isEmpty ? 0 : null,
            ),
            sliver: SliverMainAxisGroup(
              slivers: _hasSearched ? _resultSlivers(width) : _historySlivers(),
            ),
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final size = MediaQuery.sizeOf(context);
    final available = size.width - safe.horizontal;
    final wide = available >= LayoutBreakpoint.medium['width']!;
    final compact = available < LayoutBreakpoint.compact['width']!;
    final short = size.height < LayoutBreakpoint.compact['height']!;
    final margin = compact ? 16.0 : 24.0;
    final filterWidth = _FilterPane.widthFor(available);
    final paneWidth =
        available - margin * 2 - (wide ? filterWidth + margin : 0);
    final pinChips = !wide && !short;
    final chips = _FacetChips(
      controller: _controller,
      inset: margin,
      onOpen: _showFacet,
      onChanged: _edit,
    );
    final closeRow =
        wide && isDesktop() && !DesktopWindowConfig.showWindowButton;
    final top = compact || closeRow
        ? _fieldGap
        : short
            ? 16.0
            : 24.0;
    final background = Theme.of(context).scaffoldBackgroundColor;
    final results = Scaffold(
      appBar: SysAppBar(
        automaticallyImplyLeading: false,
        showWindowButton: !closeRow,
        backgroundColor: wide ? background : null,
        toolbarHeight: top + _searchFieldHeight + _fieldGap,
        // SysAppBar already ends with a gap of 8 on desktop.
        titleSpacing: margin - 8,
        title: Padding(
          padding: EdgeInsets.only(
              left: 8, right: isDesktop() ? 0 : 8, top: top - _fieldGap),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SizedBox(
              width: _SearchResultGrid.leadingWidth(paneWidth),
              child: _searchField(raised: !wide),
            ),
          ),
        ),
        bottom: pinChips
            ? PreferredSize(
                preferredSize: const Size.fromHeight(_FacetChips.height),
                child: SafeArea(top: false, bottom: false, child: chips),
              )
            : null,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _content(
          padding: EdgeInsets.fromLTRB(margin, 0, margin, margin + safe.bottom),
          width: paneWidth,
          leading: wide || pinChips ? null : chips,
        ),
      ),
    );
    return Scaffold(
      appBar: closeRow
          ? SysAppBar(
              automaticallyImplyLeading: false,
              backgroundColor: background,
              toolbarHeight: 48,
            )
          : null,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            // The outer Scaffold already consumed the keyboard inset.
            child: Builder(
              builder: (context) => MediaQuery.removePadding(
                context: context,
                removeRight: wide,
                child: results,
              ),
            ),
          ),
          if (wide)
            Padding(
              padding: EdgeInsets.only(
                top: safe.top + EmbeddedNativeControlArea.offset + top,
                right: safe.right + margin,
                bottom: safe.bottom + margin,
              ),
              child: SizedBox(
                width: filterWidth,
                child: _FilterPane(controller: _controller, onChanged: _edit),
              ),
            ),
        ],
      ),
    );
  }
}
