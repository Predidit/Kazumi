import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/card/bangumi_timeline_card.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/bean/widget/bangumi_mirror_error_widget.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/timeline/timeline_controller.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/anime_season.dart';

part 'timeline_options.dart';
part 'timeline_week_selector.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({
    super.key,
    required this.controller,
  });

  final TimelineController controller;

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  TimelineController get _controller => widget.controller;
  late final bool _showRating;

  @override
  void initState() {
    super.initState();
    _showRating = GStorage.getSetting(SettingsKeys.showRating);
    if (_controller.bangumiCalendar.isEmpty) {
      _controller.loadSeason(_controller.selectedDate);
    }
  }

  String _seasonLabel(DateTime date) {
    return '${date.year}年${getSeasonStringByMonth(date.month)}季';
  }

  void _showSeasonBottomSheet(BuildContext context) {
    final now = DateTime.now();
    final years = List.generate(20, (i) => now.year - i);
    showAdaptiveBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      maxHeightFactor: .86,
      builder: (context) => Column(
        children: [
          MaterialBottomSheetHeader(
            title: '放送季度',
            description: '正在查看 ${_seasonLabel(_controller.selectedDate)}',
            onClose: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: ListView.separated(
              padding: materialBottomSheetContentPadding,
              itemCount: years.length,
              separatorBuilder: (_, __) => const SizedBox(height: 24),
              itemBuilder: (context, index) {
                final year = years[index];
                return ContentSection(
                  title: '$year',
                  padding: const EdgeInsets.all(8),
                  child: LayoutBuilder(builder: (context, constraints) {
                    final columns =
                        MediaQuery.textScalerOf(context).scale(14) > 21 ? 2 : 4;
                    return Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final month in [1, 4, 7, 10])
                          SizedBox(
                            width: (constraints.maxWidth - 4 * (columns - 1)) /
                                columns,
                            child: _seasonButton(
                                context, DateTime(year, month), now),
                          ),
                      ],
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _seasonButton(BuildContext context, DateTime date, DateTime now) {
    final selected = isSameSeason(_controller.selectedDate, date);
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        backgroundColor:
            selected ? colors.secondaryContainer : Colors.transparent,
        foregroundColor:
            selected ? colors.onSecondaryContainer : colors.onSurface,
      ),
      onPressed: !date.isAfter(now)
          ? () {
              Navigator.of(context).pop();
              _controller.loadSeason(date);
            }
          : null,
      child: Text('${getSeasonStringByMonth(date.month)}季'),
    );
  }

  void _showOptions() {
    showAdaptiveBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      maxHeightFactor: .8,
      compactLandscapeMaxHeightFactor: 1,
      builder: (_) => _TimelineOptionsSheet(controller: _controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 7,
      initialIndex: DateTime.now().weekday - 1,
      animationDuration:
          MediaQuery.disableAnimationsOf(context) ? Duration.zero : null,
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final narrowPortrait = constraints.maxWidth < 600 &&
          constraints.maxHeight > constraints.maxWidth;
      final sidePadding = constraints.maxWidth < 600 ? 16.0 : 24.0;
      final isLandscape = MediaQuery.orientationOf(context) == Orientation.landscape;
      final safe = MediaQuery.paddingOf(context);
      final minimum = isLandscape
          ? EdgeInsets.only(right: safe.right > 0 ? safe.right : 16)
          : EdgeInsets.zero;
      final viewportWidth = constraints.maxWidth - (isLandscape ? minimum.right : safe.horizontal);
      final contentWidth = (viewportWidth - (isLandscape ? 0 : sidePadding * 2)).clamp(0.0, 1280.0);
      final remainingWidth = (viewportWidth - contentWidth).clamp(0.0, double.infinity);
      final inset = EdgeInsets.symmetric(horizontal: remainingWidth / 2);
      final minCardWidth = scaler.scale(16) > 24 ? 440.0 : 340.0;
      final columns =
          ((contentWidth + 12) / (minCardWidth + 12)).floor().clamp(1, 3);
      return Observer(builder: (context) {
        final loading = _controller.isLoading;
        final failed = _controller.isTimeOut;
        final watchingIds = _controller.loadWatchingBangumiIds();
        final calendar = _controller.filterCalendar(watchingIds);
        final today = DateTime.now();
        final currentSeason = isSameSeason(_controller.selectedDate, today);
        final seasonHeader = narrowPortrait
            ? null
            : _buildSeasonHeader(context,
                loading: loading, compact: constraints.maxHeight < 500);
        final weekHeight = _TimelineWeekSelector.heightFor(scaler) + 16;
        final weekSelector = Padding(
          padding: inset.copyWith(bottom: 16),
          child: _TimelineWeekSelector(
            counts: calendar.map((day) => day.length).toList(),
            todayIndex: currentSeason ? today.weekday - 1 : null,
            isLoading: loading || failed,
          ),
        );
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: CapsuleAppBar(
            context,
            title: narrowPortrait
                ? _buildSeasonPicker(context, loading: loading, inAppBar: true)
                : Text(
                    '时间表',
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _TimelineOptionsButton(
                  availableWidth: constraints.maxWidth,
                  sort: _controller.sort,
                  filterCount: _controller.activeFilterCount,
                  onPressed: _showOptions,
                ),
              ),
            ],
          ),
          body: SafeArea(
            minimum: minimum,
            left: !isLandscape,
            top: false,
            bottom: false,
            child: LayoutBuilder(
                builder: (context, viewport) => NestedScrollView(
                      // Keep the outer viewport clamped and unstretched so tabs stay fixed.
                      physics: const ClampingScrollPhysics(),
                      scrollBehavior: ScrollConfiguration.of(context).copyWith(
                        overscroll: false,
                        scrollbars: false,
                      ),
                      headerSliverBuilder: (context, innerBoxIsScrolled) => [
                        PinnedHeaderSliver(
                          child: SizedBox(height: MediaQuery.paddingOf(context).top),
                        ),
                        if (seasonHeader != null)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: inset.copyWith(top: 8, bottom: 20),
                              child: seasonHeader,
                            ),
                          ),
                        SliverOverlapAbsorber(
                          handle:
                              NestedScrollView.sliverOverlapAbsorberHandleFor(
                                  context),
                          sliver: SliverPersistentHeader(
                            pinned: true,
                            delegate: _WeekHeaderDelegate(
                              height: weekHeight,
                              child: weekSelector,
                            ),
                          ),
                        ),
                      ],
                      body: loading && calendar.every((day) => day.isEmpty)
                          ? _buildLoading(viewport.maxHeight, weekHeight)
                          : failed
                              ? _TimelineScrollView(
                                  slivers: [
                                    SliverPadding(
                                      padding: const EdgeInsets.all(24),
                                      sliver: SliverToBoxAdapter(
                                        child: BangumiMirrorErrorWidget(
                                          onRetry: () => _controller.loadSeason(
                                              _controller.selectedDate),
                                          onSettingsReturned: () {
                                            if (mounted) setState(() {});
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : TabBarView(
                                  children: [
                                    for (var day = 0; day < 7; day++)
                                      _buildDay(
                                        context,
                                        day: day,
                                        items: calendar[day],
                                        watchingIds: watchingIds,
                                        columns: columns,
                                        inset: inset,
                                        compact: narrowPortrait,
                                      ),
                                  ],
                                ),
                    )),
          ),
        );
      });
    });
  }

  Widget _buildLoading(double viewportHeight, double overlapHeight) {
    return LayoutBuilder(builder: (context, constraints) {
      // Center loading in the full viewport, including the scroll headers.
      final contentHeight =
          (constraints.maxHeight - overlapHeight).clamp(0.0, double.infinity);
      final headerHeight = viewportHeight - contentHeight;
      final bottomInset = headerHeight.clamp(
          0.0, (contentHeight - 48).clamp(0.0, double.infinity));
      return _TimelineScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: const Center(child: LoadingIndicator()),
            ),
          ),
        ],
      );
    });
  }

  Widget _buildSeasonPicker(BuildContext context,
      {required bool loading, bool compact = false, bool inAppBar = false}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = _seasonLabel(_controller.selectedDate);
    final style = inAppBar
        ? theme.textTheme.titleMedium
        : compact || MediaQuery.textScalerOf(context).scale(16) > 24
            ? theme.textTheme.titleLarge
            : theme.textTheme.headlineMedium;
    return Semantics(
      label: '切换放送季度，$label',
      button: true,
      enabled: !loading,
      onTap: loading ? null : () => _showSeasonBottomSheet(context),
      excludeSemantics: true,
      child: Tooltip(
        message: '切换放送季度',
        child: InkWell(
          onTap: loading ? null : () => _showSeasonBottomSheet(context),
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(label,
                      maxLines: inAppBar ? 1 : null,
                      overflow: inAppBar ? TextOverflow.ellipsis : null,
                      style: style?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700)),
                ),
                SizedBox(width: inAppBar ? 4 : 12),
                if (inAppBar)
                  const Icon(Icons.expand_more_rounded, size: 20)
                else
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: colors.secondaryContainer,
                    foregroundColor: colors.onSecondaryContainer,
                    child: const Icon(Icons.expand_more_rounded, size: 24),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSeasonHeader(BuildContext context,
      {required bool loading, required bool compact}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date = _controller.selectedDate;
    final startMonth = ((date.month - 1) ~/ 3) * 3 + 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSeasonPicker(context, loading: loading, compact: compact),
        if (!compact)
          Text(
            loading ? '正在加载放送时间表…' : '$startMonth — ${startMonth + 2} 月 · 每周放送',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );
  }

  Widget _buildDay(
    BuildContext context, {
    required int day,
    required List<BangumiItem> items,
    required Set<int> watchingIds,
    required int columns,
    required EdgeInsets inset,
    required bool compact,
  }) {
    final cardHeight = BangumiTimelineCard.heightFor(
        MediaQuery.textScalerOf(context),
        compact: compact);
    final rawCalendar = _controller.bangumiCalendar;
    final filteredOut = day < rawCalendar.length && rawCalendar[day].isNotEmpty;
    return _TimelineScrollView(
      key: PageStorageKey('timeline-day-$day'),
      slivers: [
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: inset,
              child: GeneralEmptyState(
                icon: filteredOut
                    ? Icons.filter_alt_off_rounded
                    : Icons.event_available_rounded,
                title: filteredOut ? '没有符合筛选的番剧' : '这一天暂无放送',
                actions: [
                  if (filteredOut)
                    StateActionButton.tonal(
                      onPressed: _controller.clearFilters,
                      text: '清除筛选',
                    ),
                ],
              ),
            ),
          )
        else
          SliverPadding(
            padding: inset.copyWith(bottom: 24),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: cardHeight,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = items[index];
                  return BangumiTimelineCard(
                    key: ValueKey(item.id),
                    bangumiItem: item,
                    compact: compact,
                    showRating: _showRating,
                    isWatching: watchingIds.contains(item.id),
                    onTap: () => context.pushNamed('/info/', arguments: item),
                  );
                },
                childCount: items.length,
              ),
            ),
          ),
      ],
    );
  }
}

class _TimelineScrollView extends StatelessWidget {
  const _TimelineScrollView({super.key, required this.slivers});

  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        ...slivers,
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );
  }
}

class _WeekHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _WeekHeaderDelegate({
    required this.height,
    required this.child,
  });

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      child;

  @override
  bool shouldRebuild(covariant _WeekHeaderDelegate oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.child != child;
}
