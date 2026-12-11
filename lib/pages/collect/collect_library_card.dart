part of 'collect_library_view.dart';

class _CollectPosterCard extends StatelessWidget {
  const _CollectPosterCard({
    super.key,
    required this.entry,
    this.rating,
    required this.showStatus,
    required this.onOpen,
    required this.onChangeType,
  });

  final CollectedBangumi entry;
  final String? rating;
  final bool showStatus;
  final VoidCallback onOpen;
  final ValueChanged<CollectType>? onChangeType;

  static const _coverRatio = 0.65;
  static bool _isCompact(double width) => width < 160;
  static double _titleHeight(TextScaler scaler, {bool compact = false}) =>
      (scaler.scale(compact ? 13 : 14) * 2.7).ceilToDouble();
  static double _detailsHeight(TextScaler scaler) =>
      (scaler.scale(12) * 1.4).ceilToDouble();
  static double _statusHeight(TextScaler scaler) =>
      (scaler.scale(11) * 1.4).ceilToDouble();
  static ({bool overflow, int lines}) _measure(
    String text,
    TextScaler scaler,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 12, height: 1.4, letterSpacing: 0),
      ),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: width.clamp(1.0, double.infinity));
    final result = (
      overflow: painter.didExceedMaxLines,
      lines: painter.computeLineMetrics().length.clamp(1, 2),
    );
    painter.dispose();
    return result;
  }

  static String _ratingText(String rating, TextScaler scaler, double width) {
    if (_measure(rating, scaler, width).lines == 1) return rating;
    // Keep the numeric score and its unit on the same line.
    return rating.replaceFirst(' ', '\n').replaceAll(' ', '\u00a0');
  }

  static bool _stackCompactActions(
    double width,
    TextScaler scaler, {
    String? rating,
    required bool showStatus,
  }) =>
      (rating != null &&
          _measure(
            _ratingText(rating, scaler, width - 56),
            scaler,
            width - 56,
          ).overflow) ||
      (showStatus && scaler.scale(11) * 2 > width - 56);

  static double _ratingWidth(
    double width,
    TextScaler scaler,
    String? rating,
    bool showStatus,
  ) =>
      width -
      (_stackCompactActions(
            width,
            scaler,
            rating: rating,
            showStatus: showStatus,
          )
          ? 16
          : 56);

  static int _ratingLines(
    double width,
    TextScaler scaler,
    String? rating,
    bool showStatus,
  ) {
    if (rating == null) return 0;
    final available = _ratingWidth(width, scaler, rating, showStatus);
    return _measure(
      _ratingText(rating, scaler, available),
      scaler,
      available,
    ).lines;
  }

  static int _wideLines(
    double width,
    TextScaler scaler,
    String? rating,
    bool showStatus,
  ) => _measure(
    [if (rating != null) rating, if (showStatus) '在看'].join(' · '),
    scaler,
    width - 60,
  ).lines;

  static double _compactActionsHeight(
    double width,
    TextScaler scaler, {
    String? rating,
    required bool showStatus,
  }) {
    final detailsHeight =
        _detailsHeight(scaler) *
            _ratingLines(width, scaler, rating, showStatus) +
        (showStatus ? _statusHeight(scaler) : 0.0) +
        (rating != null && showStatus ? 2.0 : 0.0);
    return _stackCompactActions(
          width,
          scaler,
          rating: rating,
          showStatus: showStatus,
        )
        ? detailsHeight + 48
        : detailsHeight.clamp(48.0, double.infinity);
  }

  static double extent(
    double width,
    TextScaler scaler, {
    String? rating,
    required bool showStatus,
  }) {
    final footerHeight = _isCompact(width)
        ? 12 +
            _titleHeight(scaler, compact: true) +
              _compactActionsHeight(
                width,
                scaler,
                rating: rating,
                showStatus: showStatus,
              )
        : 16 +
              (_titleHeight(scaler) +
                      (rating != null || showStatus
                          ? 4 +
                                _detailsHeight(scaler) *
                                    _wideLines(
                                      width,
                                      scaler,
                                      rating,
                                      showStatus,
                                    )
                          : 0))
                  .clamp(48.0, double.infinity);
    return width / _coverRatio + footerHeight;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final item = entry.bangumiItem;
    final title = CollectLibraryQuery.titleOf(entry);
    final year = DateTime.tryParse(item.airDate)?.year;
    final type = CollectType.fromValue(entry.type);
    final rating = this.rating;
    final showRating = rating != null;
    final showDetails = showStatus || showRating;

    Widget detailLine(String value, {bool status = false, int maxLines = 1}) =>
        SizedBox(
          height: (status ? _statusHeight(scaler) : _detailsHeight(scaler)) * maxLines,
          child: Text(
            value,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: status ? 11 : 12,
              height: 1.4,
              letterSpacing: 0,
              color: colors.onSurfaceVariant,
            ),
          ),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = _isCompact(constraints.maxWidth);
        final titleBlock = ExcludeSemantics(
        child: SizedBox(
          height: _titleHeight(scaler, compact: compact),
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
        final detailsBlock = ExcludeSemantics(
          child: compact
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showRating)
                      detailLine(
                        _ratingText(
                          rating,
                          scaler,
                          _ratingWidth(
                            constraints.maxWidth,
                            scaler,
                            rating,
                            showStatus,
                          ),
                        ),
                        maxLines: _ratingLines(
                          constraints.maxWidth,
                          scaler,
                          rating,
                          showStatus,
                        ),
                      ),
                    if (showStatus) ...[
                    if (showRating) const SizedBox(height: 2),
                    detailLine(type.label, status: true),
                  ],
                  ],
                )
              : detailLine(
                  [
                if (rating != null) rating,
                if (showStatus) type.label,
              ].join(' · '),
                  maxLines: _wideLines(
                    constraints.maxWidth,
                    scaler,
                    rating,
                    showStatus,
                  ),
                ),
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
                      height: _compactActionsHeight(
                        constraints.maxWidth,
                        scaler,
                        rating: rating,
                        showStatus: showStatus,
                      ),
                      child:
                          _stackCompactActions(
                            constraints.maxWidth,
                            scaler,
                            rating: rating,
                            showStatus: showStatus,
                          )
                          ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 8),
                                child: detailsBlock,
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
                              children: [Expanded(child: detailsBlock), menu],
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
                        if (showDetails) ...[
                          const SizedBox(height: 4),
                          detailsBlock,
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
            if (rating != null) rating,
          ].join('，'),
          child: InkWell(
            onTap: onOpen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: AspectRatio(
                    aspectRatio: _coverRatio,
                    child: _CollectCover(item: item),
                  ),
                ),
                Expanded(child: footer),
              ],
            ),
          ),
        ),
      );
      },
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
    final rating = this.rating?.replaceFirst(' 分', '\u00a0分');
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
                                    style:
                                        theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      height: 1.35,
                                    ),
                                  ),
                                  if (metadata.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        metadata.join('  ·  '),
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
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
