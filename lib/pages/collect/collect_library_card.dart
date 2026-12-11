part of 'collect_library_view.dart';

typedef _CollectPosterLayout = ({
  String? rating,
  String? status,
  bool compact,
  bool stacked,
  int lines,
  double actionsHeight,
  double extent,
});

class _CollectPosterMetrics {
  _CollectPosterMetrics(BuildContext context, this.width)
    : style = Theme.of(context).textTheme.bodySmall!.copyWith(
        fontSize: 12,
        height: 1.4,
        letterSpacing: 0,
      ),
      scaler = MediaQuery.textScalerOf(context),
      direction = Directionality.of(context),
      locale = Localizations.maybeLocaleOf(context);

  final double width;
  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;
  final Locale? locale;
  TextStyle get statusStyle => style.copyWith(fontSize: 11);
  final _layouts = <(String?, String?), _CollectPosterLayout>{};
  final _measurements =
      <(String, double, bool), ({int lines, double height, double width})>{};

  ({int lines, double height, double width}) _measure(
    String text,
    double available, {
    bool status = false,
  }) => _measurements.putIfAbsent((text, available, status), () {
    if (text.isEmpty) return (lines: 0, height: 0, width: 0);
    final painter = TextPainter(
      text: TextSpan(text: text, style: status ? statusStyle : style),
      textScaler: scaler,
      textDirection: direction,
      locale: locale,
    )..layout(maxWidth: available.clamp(1.0, double.infinity));
    final lines = painter.computeLineMetrics();
    final result = (
      lines: lines.length,
      height: painter.height,
      width: lines.fold<double>(
        0,
        (max, line) => line.width > max ? line.width : max,
      ),
    );
    painter.dispose();
    return result;
  });

  _CollectPosterLayout layout(String? rating, String? status) =>
      _layouts.putIfAbsent((rating, status), () {
        final compact = width < 160;
        final available = width - (compact ? 56 : 60);
        var text = _measure(
          compact ? rating ?? '' : [rating, status].nonNulls.join(' · '),
          available,
        );
        final statusText = _measure(
          compact ? status ?? '' : '',
          double.infinity,
          status: true,
        );
        final stacked =
            compact &&
            (text.lines > 2 ||
                text.width > available ||
                statusText.width > available);
        if (stacked) text = _measure(rating ?? '', width - 16);
        final detailsHeight =
            text.height +
            statusText.height +
            (compact && rating != null && status != null ? 2 : 0);
        final actionsHeight = stacked
            ? detailsHeight + 48
            : detailsHeight.clamp(48.0, double.infinity);
        final titleHeight = (scaler.scale(compact ? 13 : 14) * 2.7)
            .ceilToDouble();
        final footer = compact
            ? 12 + titleHeight + actionsHeight
            : 16 +
                  (titleHeight +
                          (rating != null || status != null
                              ? 4 + detailsHeight
                              : 0))
                      .clamp(48.0, double.infinity);
        return (
          rating: rating,
          status: status,
          compact: compact,
          stacked: stacked,
          lines: text.lines,
          actionsHeight: actionsHeight,
          extent: width / 0.65 + footer,
        );
      });
}

class _CollectPosterCard extends StatelessWidget {
  const _CollectPosterCard({
    super.key,
    required this.entry,
    required this.metrics,
    required this.layout,
    required this.onOpen,
    required this.onChangeType,
  });

  final CollectedBangumi entry;
  final _CollectPosterMetrics metrics;
  final _CollectPosterLayout layout;
  final VoidCallback onOpen;
  final ValueChanged<CollectType>? onChangeType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = entry.bangumiItem;
    final title = CollectLibraryQuery.titleOf(entry);
    final year = DateTime.tryParse(item.airDate)?.year;
    final type = CollectType.fromValue(entry.type);
    final compact = layout.compact;
    final titleBlock = ExcludeSemantics(
      child: SizedBox(
        height: (metrics.scaler.scale(compact ? 13 : 14) * 2.7).ceilToDouble(),
        child: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: compact ? 13 : 14,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
    Widget detailLine(String text, {bool status = false}) => Text(
      text,
      maxLines: status ? 1 : (layout.lines == 0 ? null : layout.lines),
      overflow: TextOverflow.ellipsis,
      textScaler: metrics.scaler,
      textDirection: metrics.direction,
      locale: metrics.locale,
      style: (status ? metrics.statusStyle : metrics.style).copyWith(
        color: colors.onSurfaceVariant,
      ),
    );
    final details = ExcludeSemantics(
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (layout.rating != null) detailLine(layout.rating!),
                if (layout.rating != null && layout.status != null)
                  const SizedBox(height: 2),
                if (layout.status != null)
                  detailLine(layout.status!, status: true),
              ],
            )
          : detailLine([layout.rating, layout.status].nonNulls.join(' · ')),
    );
    final menu = _CollectEntryMenu(entry: entry, onChanged: onChangeType);
    final footer = compact
        ? Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: titleBlock,
                ),
                SizedBox(
                  height: layout.actionsHeight,
                  child: layout.stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: details,
                            ),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: menu,
                            ),
                          ],
                        )
                      : Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: Row(
                            children: [
                              Expanded(child: details),
                              menu,
                            ],
                          ),
                        ),
                ),
              ],
            ),
          )
        : Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 0, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleBlock,
                      if (layout.rating != null || layout.status != null) ...[
                        const SizedBox(height: 4),
                        details,
                      ],
                    ],
                  ),
                ),
                menu,
              ],
            ),
          );
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(compact ? 16 : 20),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: [
          title,
          type.label,
          if (year != null) '$year 年',
          if (layout.rating != null) layout.rating,
        ].join('，'),
        child: InkWell(
          onTap: onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: AspectRatio(
                  aspectRatio: 0.65,
                  child: _CollectCover(item: item),
                ),
              ),
              Expanded(child: footer),
            ],
          ),
        ),
      ),
    );
  }
}

class _CollectListTile extends StatelessWidget {
  const _CollectListTile({
    super.key,
    required this.entry,
    this.rating,
    required this.onOpen,
    required this.onChangeType,
  });

  final CollectedBangumi entry;
  final String? rating;
  final VoidCallback onOpen;
  final ValueChanged<CollectType>? onChangeType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final item = entry.bangumiItem;
    final title = CollectLibraryQuery.titleOf(entry);
    final airDate = DateTime.tryParse(item.airDate);
    final rating = this.rating;
    final metadata = [
      if (airDate != null) '${airDate.year} 年',
      if (rating != null) rating,
    ];

    return TonalCard(
      child: Stack(
        children: [
          // Isolate menu focus and taps from card navigation.
          Positioned.fill(
            child: Semantics(
              button: true,
              label: [title, ...metadata].join('，'),
              child: InkWell(onTap: onOpen),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: SizedBox(
                      width: 80,
                      height: 120,
                      child: _CollectCover(
                        item: item,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 76),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4, bottom: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          height: 1.35,
                                        ),
                                  ),
                                  if (metadata.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        metadata.join('  ·  '),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      _CollectEntryMenu(
                        entry: entry,
                        onChanged: onChangeType,
                        showStatusLabel: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectCover extends StatelessWidget {
  const _CollectCover({
    required this.item,
    this.borderRadius,
  });
  final BangumiItem item;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => Hero(
          tag: item.id,
          transitionOnUserGestures: true,
          flightShuttleBuilder: NetworkImgLayer.heroFlightShuttleBuilder,
          child: NetworkImgLayer(
            src: item.images['large'] ?? item.images['common'] ?? '',
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            borderRadius: borderRadius,
          ),
        ),
      );
}

class _CollectEntryMenu extends StatelessWidget {
  const _CollectEntryMenu({
    required this.entry,
    required this.onChanged,
    this.showStatusLabel = false,
  });
  final CollectedBangumi entry;
  final ValueChanged<CollectType>? onChanged;
  final bool showStatusLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final type = CollectType.fromValue(entry.type);
    final title = CollectLibraryQuery.titleOf(entry);
    return KazumiMenuButton(
      enabled: onChanged != null,
      style: MenuStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(showStatusLabel ? 16 : 20),
        )),
      ),
      menuChildren: [
        for (final status
            in CollectType.values.where((type) => type.isCollected))
          KazumiMenuItem(
            selected: status == type,
            onPressed: onChanged == null || status == type
                ? null
                : () => onChanged!(status),
            label: status.label,
          ),
        const Divider(indent: 16, endIndent: 16),
        KazumiMenuItem(
          onPressed:
              onChanged == null ? null : () => onChanged!(CollectType.none),
          label: '取消收藏',
          destructive: true,
        ),
      ],
      builder: (context, toggle) {
        return showStatusLabel
            ? Tooltip(
                message: '调整《$title》的观看状态',
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.standard,
                    tapTargetSize: MaterialTapTargetSize.padded,
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 0),
                  ),
                  onPressed: toggle,
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  label: Text(type.label),
                ),
              )
            : IconButton(
                tooltip: '管理《$title》 · ${type.label}',
                onPressed: toggle,
                style: IconButton.styleFrom(
                  foregroundColor: colors.onSurfaceVariant,
                  minimumSize: const Size(48, 48),
                  visualDensity: VisualDensity.standard,
                ),
                icon: const Icon(Icons.more_horiz_rounded, size: 20),
              );
      },
    );
  }
}
