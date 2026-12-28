part of 'search_page.dart';

const _searchSortLabels = {
  'heat': '热度',
  'rank': '排名',
  'score': '评分',
  'match': '匹配',
};

const _touchTarget = ButtonStyle(
  tapTargetSize: MaterialTapTargetSize.padded,
  visualDensity: VisualDensity.standard,
);

class _ListHeader extends StatelessWidget {
  const _ListHeader({required this.title, this.note, this.action});

  final String title;
  final String? note;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16),
        child: Row(
          children: [
            SectionHeader(title: Text(title)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                note ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            if (action != null) action!,
          ],
        ),
      ),
    );
  }
}

class _SearchSortMenu extends StatelessWidget {
  const _SearchSortMenu({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => KazumiMenuButton(
        animated: true,
        menuChildren: [
          for (final sort in _searchSortLabels.entries)
            KazumiMenuItem(
              label: '按${sort.value}排序',
              selected: sort.key == value,
              onPressed: () => onChanged(sort.key),
            ),
        ],
        builder: (context, toggle) => Tooltip(
          message: '排序方式',
          child: TextButton.icon(
            onPressed: toggle,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_drop_down_rounded),
            label: Text(_searchSortLabels[value] ?? '热度'),
          ),
        ),
      );
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.query, required this.onDelete});

  final String query;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final state = SearchParser(query).toFilterState();
    final parts = [
      if (state.isIdSearch) '条目 ${state.id}',
      if (state.keyword.isNotEmpty) state.keyword,
    ];
    final filters = [
      ...state.tags,
      ..._airingLabels(state),
      ..._ratingLabels(state),
      if (state.sort != 'heat') '按${_searchSortLabels[state.sort] ?? '热度'}排序',
    ].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
      visualDensity: VisualDensity.standard,
      leading: Icon(Icons.history_rounded, color: colors.onSurfaceVariant),
      title: Text(
        parts.isEmpty ? filters : parts.join(' '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: parts.isEmpty || filters.isEmpty
          ? null
          : Text(filters, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: IconButton(
        tooltip: '删除这条搜索记录',
        style: _touchTarget,
        onPressed: onDelete,
        icon: const Icon(Icons.close_rounded),
      ),
    );
  }
}

class _SearchResultGrid extends StatelessWidget {
  const _SearchResultGrid({required this.items, required this.width});

  static const _minCardWidth = 340.0;
  static const _cardGap = 8.0;

  static int _columnsFor(double width) =>
      math.max(1, (width + _cardGap) ~/ (_minCardWidth + _cardGap));

  static double leadingWidth(double width) {
    final columns = _columnsFor(width);
    return columns <= 2 ? width : (width + _cardGap) * 2 / columns - _cardGap;
  }

  final List<BangumiItem> items;
  final double width;

  @override
  Widget build(BuildContext context) {
    final showRating = GStorage.getSetting(SettingsKeys.showRating);
    final columns = _columnsFor(width);
    final gap = columns == 1 ? splitListRowGap : _cardGap;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: gap,
        mainAxisExtent:
            _SearchResultTile.heightFor(MediaQuery.textScalerOf(context)),
      ),
      itemCount: items.length,
      itemBuilder: (context, index) => SplitListRow(
        key: ValueKey(items[index].id),
        first: columns > 1 || index == 0,
        last: columns > 1 || index == items.length - 1,
        onTap: () => context.pushNamed('/info/', arguments: items[index]),
        child: _SearchResultTile(item: items[index], showRating: showRating),
      ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({required this.item, required this.showRating});

  static const _padding = 12.0;
  static const _coverSize = Size(72, 104);
  static const _lineHeight = 1.4;

  final BangumiItem item;
  final bool showRating;

  static double heightFor(TextScaler scaler) {
    final text = (scaler.scale(16) * 2 + scaler.scale(12) + scaler.scale(14)) *
        _lineHeight;
    return _padding * 2 + math.max(_coverSize.height, text + 12);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final title = item.nameCn.isNotEmpty ? item.nameCn : item.name;
    final airDate = DateTime.tryParse(item.airDate);
    return Padding(
      padding: const EdgeInsets.all(_padding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _padding,
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ExcludeSemantics(
              child: Hero(
                tag: item.id,
                transitionOnUserGestures: true,
                flightShuttleBuilder: NetworkImgLayer.heroFlightShuttleBuilder,
                child: NetworkImgLayer(
                  src: item.images['large'] ?? item.images['common'] ?? '',
                  width: _coverSize.width,
                  height: _coverSize.height,
                  // Landscape covers fill the box by height.
                  origAspectRatio: 1,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: _lineHeight,
                  ),
                ),
                if (item.name.isNotEmpty && item.name != title) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: _lineHeight,
                    ),
                  ),
                ],
                const Spacer(),
                Row(
                  children: [
                    if (showRating && item.ratingScore > 0) ...[
                      Icon(Icons.star_rounded, size: 18, color: colors.primary),
                      const SizedBox(width: 4),
                      Text(
                        item.ratingScore.toStringAsFixed(1),
                        style: text.labelLarge?.copyWith(height: _lineHeight),
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (airDate != null)
                      Flexible(
                        child: Text(
                          '${airDate.year} 年 ${airDate.month} 月',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: _lineHeight,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
