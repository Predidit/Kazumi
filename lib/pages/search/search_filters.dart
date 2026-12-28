part of 'search_page.dart';

enum _Facet {
  genre('题材'),
  airing('放送时间'),
  rating('评分'),
  library('收藏');

  const _Facet(this.label);

  final String label;

  List<String> labelsOf(SearchPageController controller) => switch (this) {
        genre => controller.filters.tags,
        airing => _airingLabels(controller.filters),
        rating => _ratingLabels(controller.filters),
        library => [
            if (controller.notShowWatchedBangumis) '隐藏看过的',
            if (controller.notShowAbandonedBangumis) '隐藏抛弃的',
          ],
      };

  void clear(
    SearchPageController controller,
    ValueChanged<SearchFilterState> onChanged,
  ) {
    if (labelsOf(controller).isEmpty) return;
    final filters = controller.filters;
    switch (this) {
      case genre:
        onChanged(filters.copyWith(tags: const []));
      case airing:
        onChanged(
            filters.copyWith(season: '', dateRange: null, weekdays: const []));
      case rating:
        onChanged(filters.copyWith(rankRange: null, scoreRange: null));
      case library:
        controller.setNotShowWatchedBangumis(false);
        controller.setNotShowAbandonedBangumis(false);
    }
  }
}

const _weekdays = '一二三四五六日';
const _quarterLabels = ['冬季', '春季', '夏季', '秋季'];

/// Year and quarter; quarter 0 is the whole year.
(int, int)? _airingPeriod(SearchFilterState state) {
  if (state.season.isNotEmpty) {
    return (
      int.parse(state.season.substring(0, 4)),
      int.parse(state.season.substring(5)),
    );
  }
  final range = state.dateRange;
  final year = int.tryParse(range?.start.split('-').first ?? '');
  return year != null && range == _yearRange(year) ? (year, 0) : null;
}

// The search API excludes the end date.
SearchDateRange _yearRange(int year) =>
    SearchDateRange(start: '$year-01-01', end: '${year + 1}-01-01');

DateTime? _lastDay(SearchDateRange? range) {
  final end = DateTime.tryParse(range?.end ?? '');
  return end == null ? null : DateTime(end.year, end.month, end.day - 1);
}

String? _periodLabel(SearchFilterState state) {
  if (_airingPeriod(state) case (final year, final quarter)) {
    return quarter == 0 ? '$year 年' : '$year ${_quarterLabels[quarter - 1]}';
  }
  final last = _lastDay(state.dateRange);
  return last == null
      ? null
      : '${state.dateRange!.start} 至 ${formatDateTime(last)}';
}

List<String> _airingLabels(SearchFilterState state) => [
      if (_periodLabel(state) case final label?) label,
      if (state.weekdays.isNotEmpty)
        '周${state.weekdays.map((day) => _weekdays[day - 1]).join('、')}',
    ];

List<String> _ratingLabels(SearchFilterState state) {
  final score = _scoreFloor(state);
  final rank = _rankCeiling(state);
  return [
    if (score != 0)
      score == null ? '评分 ${state.scoreRange!.toToken()}' : '$score 分以上',
    if (rank != 0)
      rank == null ? '排名 ${state.rankRange!.toToken()}' : '前 $rank 名',
  ];
}

/// Zero without a limit, null for a range the presets cannot express.
int? _scoreFloor(SearchFilterState state) {
  final range = state.scoreRange;
  if (range?.isValid != true) return 0;
  final min = range!.min;
  return (range.max ?? 10) >= 10 && _scorePresets.contains(min)
      ? min!.toInt()
      : null;
}

int? _rankCeiling(SearchFilterState state) {
  final range = state.rankRange;
  if (range?.isValid != true) return 0;
  final max = range!.max;
  return (range.min ?? 1) <= 1 && _rankPresets.contains(max) ? max : null;
}

const _scorePresets = [6, 7, 8, 9];
const _rankPresets = [100, 500, 1000];

class _FacetChips extends StatelessWidget {
  const _FacetChips({
    required this.controller,
    required this.inset,
    required this.onOpen,
    required this.onChanged,
  });

  static const height = 48.0;

  final SearchPageController controller;
  final double inset;
  final ValueChanged<_Facet> onOpen;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: Observer(
          builder: (context) => ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            children: [
              for (final facet in _Facet.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: _chip(facet, facet.labelsOf(controller)),
                ),
              _ClearFacets(
                controller: controller,
                facets: _Facet.values,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      );

  Widget _chip(_Facet facet, List<String> labels) => FilterChip(
        selected: labels.isNotEmpty,
        showCheckmark: false,
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
        labelPadding: const EdgeInsetsDirectional.only(start: 8),
        onSelected: (_) => onOpen(facet),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 176),
              child: Text(
                switch (labels) {
                  [] => facet.label,
                  [final label] => label,
                  [final label, ...final rest] => '$label +${rest.length}',
                },
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded, size: 18),
          ],
        ),
      );
}

class _FacetSheet extends StatelessWidget {
  const _FacetSheet({required this.controller, required this.facet});

  final SearchPageController controller;
  final _Facet facet;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MaterialBottomSheetHeader(
              title: facet.label,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ClearFacets(
                    controller: controller,
                    facets: [facet],
                    onChanged: controller.setFilters,
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: materialBottomSheetContentPadding,
                child: _FacetControls(
                  controller: controller,
                  facet: facet,
                  onChanged: controller.setFilters,
                ),
              ),
            ),
          ],
        ),
      );
}

class _FilterPane extends StatelessWidget {
  const _FilterPane({required this.controller, required this.onChanged});

  static double widthFor(double available) => available >= 1200 ? 412 : 360;

  final SearchPageController controller;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DragToMoveArea(
            child: SizedBox(
              height: _searchFieldHeight,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 24, end: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text('筛选', style: theme.textTheme.titleLarge),
                      ),
                    ),
                    _ClearFacets(
                      controller: controller,
                      facets: _Facet.values,
                      onChanged: onChanged,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
              children: [
                for (final facet in _Facet.values) ...[
                  if (facet != _Facet.genre) const SizedBox(height: 24),
                  SectionHeader(title: Text(facet.label)),
                  const SizedBox(height: 8),
                  _FacetControls(
                    controller: controller,
                    facet: facet,
                    onChanged: onChanged,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ClearFacets extends StatelessWidget {
  const _ClearFacets({
    required this.controller,
    required this.facets,
    required this.onChanged,
  });

  final SearchPageController controller;
  final List<_Facet> facets;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) =>
            facets.any((facet) => facet.labelsOf(controller).isNotEmpty)
                ? TextButton(
                    onPressed: () {
                      for (final facet in facets) {
                        facet.clear(controller, onChanged);
                      }
                    },
                    child: const Text('清除'),
                  )
                : const SizedBox.shrink(),
      );
}

class _FacetControls extends StatelessWidget {
  const _FacetControls({
    required this.controller,
    required this.facet,
    required this.onChanged,
  });

  final SearchPageController controller;
  final _Facet facet;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) => switch (facet) {
          _Facet.genre => _GenreControls(controller.filters, onChanged),
          _Facet.airing => _AiringControls(controller.filters, onChanged),
          _Facet.rating => _RatingControls(controller.filters, onChanged),
          _Facet.library => Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('隐藏看过的'),
                  value: controller.notShowWatchedBangumis,
                  onChanged: controller.setNotShowWatchedBangumis,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('隐藏抛弃的'),
                  value: controller.notShowAbandonedBangumis,
                  onChanged: controller.setNotShowAbandonedBangumis,
                ),
              ],
            ),
        },
      );
}

class _ChoiceChips<T> extends StatelessWidget {
  const _ChoiceChips({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onToggled,
  });

  final Iterable<T> values;
  final List<T> selected;
  final String Function(T) labelOf;
  final void Function(T value, bool selected) onToggled;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 8,
        children: [
          for (final value in values)
            FilterChip(
              label: Text(labelOf(value)),
              selected: selected.contains(value),
              showCheckmark: false,
              visualDensity: VisualDensity.standard,
              materialTapTargetSize: MaterialTapTargetSize.padded,
              onSelected: (selected) => onToggled(value, selected),
            ),
        ],
      );
}

class _GenreControls extends StatefulWidget {
  const _GenreControls(this.state, this.onChanged);

  final SearchFilterState state;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  State<_GenreControls> createState() => _GenreControlsState();
}

class _GenreControlsState extends State<_GenreControls> {
  final _custom = TextEditingController();

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  void _toggle(String tag, bool selected) => widget.onChanged(
        widget.state.copyWith(tags: [
          for (final current in widget.state.tags)
            if (current != tag) current,
          if (selected) tag,
        ]),
      );

  void _addCustom() {
    // The query syntax separates tags by spaces.
    final tag = _custom.text.replaceAll(RegExp(r'\s+'), '');
    if (tag.isEmpty) return;
    _custom.clear();
    _toggle(tag, true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ChoiceChips(
          values: {...defaultAnimeTags, ...widget.state.tags},
          selected: widget.state.tags,
          labelOf: (tag) => tag,
          onToggled: _toggle,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _custom,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _addCustom(),
          decoration: InputDecoration(
            hintText: '其他标签',
            filled: true,
            fillColor: colors.surfaceContainerHighest,
            visualDensity: VisualDensity.standard,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            suffixIcon: IconButton(
              tooltip: '添加标签',
              onPressed: _addCustom,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ),
      ],
    );
  }
}

ButtonSegment<int> _segment(int value, String label) => ButtonSegment(
      value: value,
      label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    );

class _AiringControls extends StatelessWidget {
  const _AiringControls(this.state, this.onChanged);

  final SearchFilterState state;
  final ValueChanged<SearchFilterState> onChanged;

  void _setPeriod(int year, int quarter) => onChanged(quarter == 0
      ? state.copyWith(season: '', dateRange: _yearRange(year))
      : state.copyWith(season: '${year}Q$quarter', dateRange: null));

  Future<void> _pickRange(BuildContext context) async {
    final range = state.effectiveDateRange;
    final start = DateTime.tryParse(range?.start ?? '');
    final end = _lastDay(range);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1970),
      lastDate: DateTime(DateTime.now().year + 3, 12, 31),
      initialDateRange: start != null && end != null && !end.isBefore(start)
          ? DateTimeRange(start: start, end: end)
          : null,
    );
    if (picked == null) return;
    final last = picked.end;
    onChanged(state.copyWith(
      season: '',
      dateRange: SearchDateRange(
        start: formatDateTime(picked.start),
        end: formatDateTime(DateTime(last.year, last.month, last.day + 1)),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final period = _airingPeriod(state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: KazumiMenuButton(
                style: const MenuStyle(
                  maximumSize: WidgetStatePropertyAll(Size(240, 350)),
                ),
                menuChildren: [
                  KazumiMenuItem(
                    label: '不限年份',
                    selected: period == null && state.dateRange == null,
                    onPressed: () =>
                        onChanged(state.copyWith(season: '', dateRange: null)),
                  ),
                  for (var year = now.year + 1; year >= 1980; year--)
                    KazumiMenuItem(
                      label: '$year 年',
                      selected: year == period?.$1,
                      onPressed: () => _setPeriod(year, period?.$2 ?? 0),
                    ),
                ],
                builder: (context, toggle) => FilledButton.icon(
                  onPressed: toggle,
                  style: _controlStyle(colors),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.arrow_drop_down_rounded),
                  label: Text(
                    period != null
                        ? '${period.$1} 年'
                        : _periodLabel(state) ?? '不限年份',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            IconButton.filled(
              tooltip: '自定义日期',
              onPressed: () => _pickRange(context),
              style: _controlStyle(colors),
              icon: const Icon(Icons.date_range_rounded, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ConnectedButtonGroup<int>(
          color: colors.surfaceContainerHighest,
          segments: [
            _segment(0, '全年'),
            for (final (index, label) in _quarterLabels.indexed)
              _segment(index + 1, label),
          ],
          selected: period?.$2,
          onSelected: (quarter) => _setPeriod(period?.$1 ?? now.year, quarter),
        ),
        const SizedBox(height: 8),
        _ChoiceChips(
          values: List.generate(7, (index) => index + 1),
          selected: state.weekdays,
          labelOf: (day) => '周${_weekdays[day - 1]}',
          onToggled: (day, selected) => onChanged(state.copyWith(
            weekdays: [
              for (var value = 1; value <= 7; value++)
                if (value == day ? selected : state.weekdays.contains(value))
                  value,
            ],
          )),
        ),
      ],
    );
  }

  ButtonStyle _controlStyle(ColorScheme colors) => ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHighest),
        foregroundColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
        iconColor: WidgetStatePropertyAll(colors.onSurfaceVariant),
        minimumSize: const WidgetStatePropertyAll(Size.square(40)),
        visualDensity: VisualDensity.standard,
      );
}

class _RatingControls extends StatelessWidget {
  const _RatingControls(this.state, this.onChanged);

  final SearchFilterState state;
  final ValueChanged<SearchFilterState> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConnectedButtonGroup<int>(
          color: color,
          segments: [
            _segment(0, '不限'),
            for (final score in _scorePresets) _segment(score, '$score+'),
          ],
          selected: _scoreFloor(state),
          onSelected: (score) => onChanged(state.copyWith(
            scoreRange:
                score == 0 ? null : SearchDoubleRange(min: score.toDouble()),
          )),
        ),
        const SizedBox(height: 24),
        const SectionHeader(title: Text('排名')),
        const SizedBox(height: 8),
        ConnectedButtonGroup<int>(
          color: color,
          segments: [
            _segment(0, '不限'),
            for (final rank in _rankPresets) _segment(rank, '前 $rank'),
          ],
          selected: _rankCeiling(state),
          onSelected: (rank) => onChanged(state.copyWith(
            rankRange: rank == 0 ? null : SearchIntRange(min: 1, max: rank),
          )),
        ),
      ],
    );
  }
}
