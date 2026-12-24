import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/my/watch_stats.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

enum MyDestination {
  theme,
  player,
  danmaku,
  rules,
  history,
  downloads,
  sync,
  storage,
  about,
}

const _gap = 8.0;
const _tileRadius = BorderRadius.all(Radius.circular(28));
const _pressedShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(16)),
);

class MySpaceView extends StatelessWidget {
  const MySpaceView({
    super.key,
    required this.stats,
    required this.onOpen,
  });

  final WatchStats stats;
  final ValueChanged<MyDestination> onOpen;

  static const inset = 24.0;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const PageStorageKey('my-space'),
      padding: const EdgeInsets.fromLTRB(inset, 12, inset, inset),
      child: Center(
        child: LayoutBuilder(
          // Scales the layout down below its minimum width.
          builder: (context, constraints) => FittedBox(
            child: SizedBox(
              width: constraints.maxWidth.clamp(512.0, 1600.0),
              child: _WideSpaceLayout(stats: stats, onOpen: onOpen),
            ),
          ),
        ),
      ),
    );
  }
}

class _WideSpaceLayout extends StatelessWidget {
  const _WideSpaceLayout({required this.stats, required this.onOpen});

  final WatchStats stats;
  final ValueChanged<MyDestination> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AdaptivePair(
          first: const _SpaceHeading(),
          second: _WatchStatsPanel(
            bangumiCount: stats.watchedBangumiCount,
            episodeCount: stats.watchedEpisodeCount,
          ),
        ),
        const SizedBox(height: 24),
        _AdaptivePair(
          first: _RulesTile(onTap: () => onOpen(MyDestination.rules)),
          second: _AdaptivePair(
            first: _ToolTile(
              icon: Icons.history_rounded,
              title: '历史记录',
              caption: stats.watchedBangumiCount == 0 ? '暂无观看记录' : '查看观看记录',
              color: colors.secondaryContainer,
              foreground: colors.onSecondaryContainer,
              onTap: () => onOpen(MyDestination.history),
            ),
            second: _ToolTile(
              icon: Icons.download_rounded,
              title: '离线下载',
              caption: stats.downloadTaskCount == 0
                  ? '管理离线内容'
                  : '${stats.downloadTaskCount} 集下载任务',
              color: colors.tertiaryContainer,
              foreground: colors.onTertiaryContainer,
              onTap: () => onOpen(MyDestination.downloads),
            ),
          ),
        ),
        const SizedBox(height: _gap),
        _AdaptivePair(
          first: _PreferencesPanel(onOpen: onOpen),
          second: _AdaptivePair(
            first: _ToolTile(
              icon: Icons.cloud_sync_rounded,
              title: '同步备份',
              caption: '跨设备同步数据',
              color: colors.surfaceContainer,
              foreground: colors.onSurface,
              onTap: () => onOpen(MyDestination.sync),
            ),
            second: _ToolTile(
              icon: Icons.cleaning_services_rounded,
              title: '存储管理',
              caption: '缓存与日志',
              color: colors.surfaceContainer,
              foreground: colors.onSurface,
              onTap: () => onOpen(MyDestination.storage),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.center,
          child: _ExpressiveAction(
            color: colors.surfaceContainerLow,
            foreground: colors.onSurfaceVariant,
            shape: const StadiumBorder(),
            onTap: () => onOpen(MyDestination.about),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.info_outline_rounded, size: 20),
                  SizedBox(width: 8),
                  Flexible(child: Text('关于 Kazumi')),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WatchStatsPanel extends StatelessWidget {
  const _WatchStatsPanel({
    required this.bangumiCount,
    required this.episodeCount,
  });

  final int bangumiCount;
  final int episodeCount;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('观看统计',
                style: Theme.of(context)
                    .textTheme
                    .labelMedium
                    ?.copyWith(color: colors.onSurfaceVariant)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _StatCount(value: bangumiCount, label: '看过番剧'),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(Icons.auto_awesome_rounded,
                      color: colors.primary, size: 20),
                ),
                Expanded(
                  child: _StatCount(value: episodeCount, label: '观看集数'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCount extends StatelessWidget {
  const _StatCount({required this.value, required this.label});

  final int value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        // Scale large totals without shrinking their labels.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('$value',
              style: theme.textTheme.displaySmall?.copyWith(
                  color: theme.colorScheme.onSurface,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        const SizedBox(height: 2),
        Text(label,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

class _SpaceHeading extends StatelessWidget {
  const _SpaceHeading();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '个人中心',
              style: Theme.of(context).textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                    height: 1.2,
                  ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        StateIconBadge(
          shape: MaterialShapes.sunny,
          icon: Icons.sentiment_satisfied_alt_rounded,
          size: 64,
          iconSize: 28,
          backgroundColor: colors.tertiaryContainer,
          foregroundColor: colors.onTertiaryContainer,
        ),
        const SizedBox(width: 24),
      ],
    );
  }
}

class _RulesTile extends StatelessWidget {
  const _RulesTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return _ExpressiveAction(
      color: colors.primary,
      foreground: colors.onPrimary,
      shape: RoundedRectangleBorder(
        borderRadius: _tileRadius.copyWith(topRight: const Radius.circular(64)),
      ),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('规则设置',
                      style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.onPrimary)),
                  const SizedBox(height: 6),
                  Text('管理番剧来源',
                      style:
                          text.bodyMedium?.copyWith(color: colors.onPrimary)),
                  const SizedBox(height: 20),
                  _ArrowCue(
                      color: colors.onPrimary, foreground: colors.primary),
                ],
              ),
            ),
            const SizedBox(width: 12),
            StateIconBadge(
              shape: MaterialShapes.clover4Leaf,
              icon: Icons.extension_rounded,
              size: 80,
              iconSize: 36,
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.icon,
    required this.title,
    required this.caption,
    required this.color,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String caption;
  final Color color;
  final Color foreground;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return _ExpressiveAction(
      color: color,
      foreground: foreground,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 32),
                const Spacer(),
                const Icon(Icons.arrow_forward_rounded, size: 20),
              ],
            ),
            const SizedBox(height: 24),
            const Spacer(),
            Text(title,
                style: text.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700, color: foreground)),
            const SizedBox(height: 6),
            Text(caption,
                style:
                    text.bodySmall?.copyWith(color: foreground, height: 1.4)),
          ],
        ),
      ),
    );
  }
}

class _PreferencesPanel extends StatefulWidget {
  const _PreferencesPanel({required this.onOpen});

  final ValueChanged<MyDestination> onOpen;

  @override
  State<_PreferencesPanel> createState() => _PreferencesPanelState();
}

class _PreferencesPanelState extends State<_PreferencesPanel> {
  static const _entries = [
    ('外观', Icons.palette_rounded, MyDestination.theme),
    ('播放', Icons.play_circle_rounded, MyDestination.player),
    ('弹幕', Icons.subtitles_rounded, MyDestination.danmaku),
  ];

  int? _pressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: _tileRadius,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('偏好设置',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700, color: colors.onSurface)),
            ),
            const SizedBox(height: 16),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _gap,
                children: [
                  for (var i = 0; i < _entries.length; i++)
                    SpringBuilder(
                      value: _widthOf(i),
                      spring: ExpressiveMotion.fastSpatial,
                      builder: (context, width, child) => Expanded(
                        flex: (width * 1000).round(),
                        child: child!,
                      ),
                      child: _button(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// M3 button groups widen the pressed button by 15%, taken from its neighbors.
  double _widthOf(int index) {
    const growth = 0.15;
    final pressed = _pressed;
    if (pressed == null || (pressed - index).abs() > 1) return 1;
    if (pressed == index) return 1 + growth;
    final isEdge = pressed == 0 || pressed == _entries.length - 1;
    return 1 - (isEdge ? growth : growth / 2);
  }

  Widget _button(int index) {
    final (label, icon, destination) = _entries[index];
    final colors = Theme.of(context).colorScheme;
    return _ExpressiveAction(
      color: colors.secondaryContainer,
      foreground: colors.onSecondaryContainer,
      shape: const StadiumBorder(),
      onPressedChanged: (value) {
        if (value || _pressed == index) {
          setState(() => _pressed = value ? index : null);
        }
      },
      onTap: () => widget.onOpen(destination),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32),
            const SizedBox(height: 8),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class MySettingsButton extends StatelessWidget {
  const MySettingsButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: '全部设置',
      child: SpringButtonShape(
        style: StateActionButton.styleOf(context).copyWith(
          backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
          foregroundColor: WidgetStatePropertyAll(colors.onSurface),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
        ),
        builder: (style, states) => FilledButton.tonalIcon(
          style: style,
          statesController: states,
          onPressed: onTap,
          icon: const Icon(Icons.tune_rounded, size: 20),
          label: const Text('设置'),
        ),
      ),
    );
  }
}

class _ArrowCue extends StatelessWidget {
  const _ArrowCue({required this.color, required this.foreground});

  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: 52,
          height: 40,
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(20)),
          child: Icon(Icons.arrow_forward_rounded, color: foreground, size: 24),
        ),
      );
}

class _ExpressiveAction extends StatefulWidget {
  const _ExpressiveAction({
    required this.color,
    required this.foreground,
    required this.onTap,
    required this.child,
    this.shape = const RoundedRectangleBorder(borderRadius: _tileRadius),
    this.onPressedChanged,
  });

  final Color color;
  final Color foreground;
  final VoidCallback onTap;
  final Widget child;
  final OutlinedBorder shape;
  final ValueChanged<bool>? onPressedChanged;

  @override
  State<_ExpressiveAction> createState() => _ExpressiveActionState();
}

class _ExpressiveActionState extends State<_ExpressiveAction> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: SpringBuilder(
        value: _pressed ? 1 : 0,
        spring: ExpressiveMotion.fastSpatial,
        builder: (context, press, child) => Material(
          color: widget.color,
          shape: OutlinedBorder.lerp(widget.shape, _pressedShape, press),
          clipBehavior: Clip.antiAlias,
          animationDuration: Duration.zero,
          child: child,
        ),
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) {
            setState(() => _pressed = value);
            widget.onPressedChanged?.call(value);
          },
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed) ||
                states.contains(WidgetState.focused)) {
              return widget.foreground.withValues(alpha: .10);
            }
            if (states.contains(WidgetState.hovered)) {
              return widget.foreground.withValues(alpha: .08);
            }
            return null;
          }),
          child: IconTheme.merge(
            data: IconThemeData(color: widget.foreground),
            child: DefaultTextStyle.merge(
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: widget.foreground,
                  ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _AdaptivePair extends StatelessWidget {
  const _AdaptivePair({
    required this.first,
    required this.second,
  });

  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _gap,
        children: [
          Expanded(child: first),
          Expanded(child: second),
        ],
      ),
    );
  }
}
