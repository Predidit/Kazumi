import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/my/watch_stats.dart';
import 'package:kazumi/pages/my/my_space_view.dart';
import 'package:kazumi/utils/constants.dart';

const _gap = 8.0;
const _padding = EdgeInsets.fromLTRB(16, 0, 16, 16);
const _sectionGap = 16.0;

class MyCompactView extends StatelessWidget {
  const MyCompactView({
    super.key,
    required this.stats,
    required this.ruleCount,
    required this.onOpen,
  });

  final WatchStats stats;
  final int ruleCount;
  final ValueChanged<MyDestination> onOpen;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final tileHeight = math.max(80.0, 64 * textScale);
    final colors = Theme.of(context).colorScheme;
    final rows = [
      [
        _Tile(
          title: '历史记录',
          caption: '${stats.watchedBangumiCount} 部番剧 · '
              '${stats.watchedEpisodeCount} 集',
          icon: Icons.history_rounded,
          color: colors.primary,
          foreground: colors.onPrimary,
          onTap: () => onOpen(MyDestination.history),
        ),
      ],
      [
        _Tile(
          title: '下载',
          caption: '${stats.downloadTaskCount} 集',
          icon: Icons.download_rounded,
          color: colors.secondaryContainer,
          foreground: colors.onSecondaryContainer,
          onTap: () => onOpen(MyDestination.downloads),
        ),
        _Tile(
          title: '规则',
          caption: '$ruleCount 条',
          icon: Icons.extension_rounded,
          color: colors.secondaryContainer,
          foreground: colors.onSecondaryContainer,
          onTap: () => onOpen(MyDestination.rules),
        ),
      ],
      [
        _Tile(
          title: '外观',
          icon: Icons.palette_rounded,
          color: colors.surfaceContainerHigh,
          foreground: colors.onSurface,
          onTap: () => onOpen(MyDestination.theme),
        ),
        _Tile(
          title: '同步',
          icon: Icons.cloud_sync_rounded,
          color: colors.surfaceContainerHigh,
          foreground: colors.onSurface,
          onTap: () => onOpen(MyDestination.sync),
        ),
      ],
    ];
    final tiles = Column(
      spacing: _gap,
      children: [
        for (final row in rows)
          SizedBox(
            height: tileHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _gap,
              children: [for (final tile in row) Expanded(child: tile)],
            ),
          ),
      ],
    );
    return LayoutBuilder(builder: (context, constraints) {
      final stacked = constraints.maxWidth < LayoutBreakpoint.compact['width']!;
      final viewport = constraints.maxHeight - _padding.vertical;
      // Fill the screen, so the page only scrolls when space runs out.
      final heroHeight = stacked
          ? (viewport - tileHeight * 3 - _gap * 2 - _sectionGap)
              .clamp((320 * textScale).clamp(320.0, 480.0), 520.0)
          : viewport.clamp(280.0, 520.0);
      final hero = SizedBox(
        height: heroHeight,
        child: _WeekChart(week: stats.week),
      );
      return SingleChildScrollView(
        key: const PageStorageKey('my-space'),
        padding: _padding,
        child: stacked
            ? Column(spacing: _sectionGap, children: [hero, tiles])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: _sectionGap,
                children: [Expanded(child: hero), Expanded(child: tiles)],
              ),
      );
    });
  }
}

class _WeekChart extends StatelessWidget {
  const _WeekChart({required this.week});

  final List<WatchedDay> week;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final total = week.fold(0, (sum, day) => sum + day.episodes);
    final most = week.fold(1, (most, day) => math.max(most, day.episodes));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '近 7 天观看',
          style: text.titleMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          spacing: 8,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$total',
                  textScaler: TextScaler.noScaling,
                  style: text.displayLarge?.copyWith(
                    color: colors.onSurface,
                    fontSize: 88,
                    height: 1.1,
                    letterSpacing: -3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Text(
              '集',
              style: text.headlineSmall?.copyWith(color: colors.onSurface),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _gap,
            children: [
              for (final day in week)
                Expanded(
                  child: _buildDay(context, day, most, day == week.last),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDay(BuildContext context, WatchedDay day, int most, bool today) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final label = today ? '今天' : '周${'一二三四五六日'[day.date.weekday - 1]}';
    return Semantics(
      label: '$label ${day.episodes} 集',
      excludeSemantics: true,
      child: Column(
        spacing: 8,
        children: [
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight * day.episodes / most;
              return Container(
                alignment: Alignment.bottomCenter,
                decoration: ShapeDecoration(
                  color: colors.surfaceContainerHigh,
                  shape: const StadiumBorder(),
                ),
                child: day.episodes == 0
                    ? null
                    : Container(
                        height: math.max(width, height),
                        alignment: Alignment.topCenter,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: ShapeDecoration(
                          color: today
                              ? colors.tertiary
                              : colors.tertiaryContainer,
                          shape: const StadiumBorder(),
                        ),
                        child: SizedBox(
                          height: width,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${day.episodes}',
                              style: text.titleMedium?.copyWith(
                                color: today
                                    ? colors.onTertiary
                                    : colors.onTertiaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
              );
            }),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: text.labelLarge?.copyWith(
                color: today ? colors.onSurface : colors.onSurfaceVariant,
                fontWeight: today ? FontWeight.w700 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.title,
    required this.icon,
    required this.color,
    required this.foreground,
    required this.onTap,
    this.caption,
  });

  final String title;
  final String? caption;
  final IconData icon;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SpringButtonShape(
      style: StateActionButton.styleOf(context).copyWith(
        backgroundColor: WidgetStatePropertyAll(color),
        foregroundColor: WidgetStatePropertyAll(foreground),
        padding:
            const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        shape: WidgetStateProperty.resolveWith((states) => states
                .contains(WidgetState.pressed)
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))
            : const StadiumBorder()),
      ),
      builder: (style, states) => FilledButton.tonal(
        style: style,
        statesController: states,
        onPressed: onTap,
        child: Row(
          spacing: 16,
          children: [
            Icon(icon, size: 28),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.titleMedium?.copyWith(
                        color: foreground, fontWeight: FontWeight.w700),
                  ),
                  if (caption != null)
                    Text(
                      caption!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(color: foreground),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
