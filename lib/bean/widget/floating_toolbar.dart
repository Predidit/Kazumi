import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';

const double _barPadding = 8;

class _FloatingToolbar extends StatelessWidget {
  const _FloatingToolbar({required this.children, this.vibrant = false});

  final List<Widget> children;
  final bool vibrant;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = vibrant
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    return Material(
      color: vibrant ? colors.primaryContainer : colors.surfaceContainer,
      shape: const StadiumBorder(),
      elevation: 6,
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: foreground,
            fixedSize: const Size.square(48),
          ),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: foreground),
          child: SizedBox(
            height: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _barPadding),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: children,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SelectionToolbar extends StatelessWidget {
  const SelectionToolbar({
    super.key,
    required this.label,
    required this.allSelected,
    required this.onClose,
    required this.onToggleAll,
    required this.onDelete,
  });

  final String label;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback? onToggleAll;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => _FloatingToolbar(
    vibrant: true,
    children: [
      IconButton(
        tooltip: '退出多选',
        onPressed: onClose,
        icon: const Icon(Icons.close_rounded),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(label),
      ),
      IconButton(
        tooltip: allSelected ? '取消全选' : '全选',
        onPressed: onToggleAll,
        icon: const Icon(Icons.select_all_rounded),
      ),
      IconButton(
        tooltip: '删除所选',
        onPressed: onDelete,
        icon: const Icon(Icons.delete_rounded),
      ),
    ],
  );
}

class FloatingToolbarTabs extends StatelessWidget {
  const FloatingToolbarTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<({IconData icon, String title})> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  static const _spacing = 4.0;

  /// Matches the space left above and below a tab.
  static const _edge = 12.0;
  static const _minPadding = 10.0;
  static const _maxPadding = 16.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final labels = TextPainter(
        text: TextSpan(
          text: tabs.map((tab) => tab.title).join(),
          style: Theme.of(context).textTheme.labelLarge,
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final space =
          constraints.maxWidth -
          labels.width -
          _spacing * (tabs.length - 1) -
          _edge * 2;
      labels.dispose();
      final sides = tabs.length * 2;
      final showIcon = space - _ToolbarTab.iconExtent >= _minPadding * sides;
      final padding =
          (showIcon ? space - _ToolbarTab.iconExtent : space) / sides;
      return _FloatingToolbar(
        children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _edge - _barPadding,
                ),
                child: Row(
                  spacing: _spacing,
                  children: [
                    for (final (index, tab) in tabs.indexed)
                      _ToolbarTab(
                        icon: tab.icon,
                        label: tab.title,
                        padding: padding.clamp(_minPadding, _maxPadding),
                        showIcon: showIcon,
                        selected: selected == index,
                        onPressed: () => onSelected(index),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _ToolbarTab extends StatelessWidget {
  const _ToolbarTab({
    required this.icon,
    required this.label,
    required this.padding,
    required this.showIcon,
    required this.selected,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final double padding;
  final bool showIcon;
  final bool selected;
  final VoidCallback onPressed;

  static const _iconSize = 20.0;
  static const _iconSpace = 8.0;
  static const iconExtent = _iconSize + _iconSpace;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 40),
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.standard,
          padding: EdgeInsets.symmetric(horizontal: padding),
          shape: const StadiumBorder(),
          backgroundColor: selected
              ? colors.secondaryContainer
              : Colors.transparent,
          foregroundColor: foreground,
          iconColor: foreground,
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SpringBuilder(
              value: selected && showIcon ? 1 : 0,
              spring: ExpressiveMotion.fastSpatial,
              builder: (context, reveal, child) => ClipRect(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: math.max(0, reveal),
                  child: Opacity(opacity: reveal.clamp(0, 1), child: child),
                ),
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: _iconSpace),
                child: Icon(icon, size: _iconSize),
              ),
            ),
            Text(label),
          ],
        ),
      ),
    );
  }
}
