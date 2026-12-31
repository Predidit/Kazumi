import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:kazumi/bean/widget/tonal_card.dart';

// Material 3 Expressive segmented list item tokens.
const double splitListRowGap = 2;
const double _outerRadius = tonalCardRadius;
const double _innerRadius = 4;
const double _hoveredRadius = 12;
const double _disabledOpacity = 0.38;
const double _hoverOpacity = 0.08;
const double _focusOpacity = 0.10;
const double _pressedOpacity = 0.10;

/// M3E state layer overlay color for segmented rows.
WidgetStateProperty<Color?> splitListOverlayColor(Color content) =>
    WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return content.withValues(alpha: _pressedOpacity);
      }
      if (states.contains(WidgetState.focused)) {
        return content.withValues(alpha: _focusOpacity);
      }
      if (states.contains(WidgetState.hovered)) {
        return content.withValues(alpha: _hoverOpacity);
      }
      return null;
    });

/// Resting shape of a row, for surfaces that cannot be a [SplitListRow].
BorderRadius splitListRowRadius({required bool first, required bool last}) {
  return BorderRadius.vertical(
    top: Radius.circular(first ? _outerRadius : _innerRadius),
    bottom: Radius.circular(last ? _outerRadius : _innerRadius),
  );
}

/// For a text field that fills a [SplitListRow].
InputDecoration splitListFieldDecoration(
  BuildContext context, {
  required String label,
  String? hint,
  String? helper,
  Widget? suffixIcon,
}) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final text = theme.textTheme;
  final disabled = colors.onSurface.withValues(alpha: _disabledOpacity);
  final labelBase = text.bodyLarge ?? const TextStyle(fontSize: 16);

  return InputDecoration(
    labelText: label,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: labelBase.copyWith(color: colors.onSurfaceVariant),
    // InputDecorator scales floatingLabelStyle by 0.75 (16sp -> 12sp).
    floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
      final color = states.contains(WidgetState.disabled)
          ? disabled
          : states.contains(WidgetState.error)
              ? colors.error
              : states.contains(WidgetState.focused)
                  ? colors.primary
                  : colors.onSurfaceVariant;
      return labelBase.copyWith(color: color);
    }),
    hintText: hint,
    hintStyle: text.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
    helperText: helper,
    helperMaxLines: 4,
    helperStyle: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
    suffixIcon: suffixIcon == null
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: 4),
            child: suffixIcon,
          ),
    suffixIconColor: WidgetStateColor.resolveWith(
      (states) => states.contains(WidgetState.disabled)
          ? disabled
          : colors.onSurfaceVariant,
    ),
    filled: false,
    border: InputBorder.none,
    visualDensity: VisualDensity.standard,
    contentPadding: EdgeInsetsDirectional.fromSTEB(
      16,
      16,
      16,
      helper == null ? 16 : 4,
    ),
  );
}

class SplitListRow extends StatefulWidget {
  const SplitListRow({
    super.key,
    required this.child,
    this.first = false,
    this.last = false,
    this.selected = false,
    this.color,
    this.onTap,
    this.onLongPress,
  });

  final Widget child;
  final bool first;
  final bool last;
  final bool selected;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Pass to a child InkWell so its interactions shape the row.
  static WidgetStatesController? statesOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<_SplitRowScope>()?.states;
  }

  /// [color] blended toward the selected content color as the row selects.
  static Color contentColorOf(BuildContext context, Color color) {
    final scope = context.dependOnInheritedWidgetOfExactType<_SplitRowScope>();
    return Color.lerp(
      color,
      Theme.of(context).colorScheme.onSecondaryContainer,
      scope?.selection ?? 0,
    )!;
  }

  @override
  State<SplitListRow> createState() => _SplitListRowState();
}

class _SplitListRowState extends State<SplitListRow> {
  final _states = WidgetStatesController();
  double? _interactionRadius;

  @override
  void initState() {
    super.initState();
    _states.addListener(_handleStates);
  }

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  void _handleStates() => runOutsideBuild(() {
        if (!mounted) return;
        final states = _states.value;
        final radius = states.contains(WidgetState.disabled)
            ? null
            : states.contains(WidgetState.pressed) ||
                    states.contains(WidgetState.focused)
                ? _outerRadius
                : states.contains(WidgetState.hovered)
                    ? _hoveredRadius
                    : null;
        if (radius != _interactionRadius) {
          setState(() => _interactionRadius = radius);
        }
      });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radius = widget.selected ? _outerRadius : _interactionRadius;
    final interactive = widget.onTap != null || widget.onLongPress != null;
    return SpringBuilder(
      value: radius ?? (widget.first ? _outerRadius : _innerRadius),
      spring: ExpressiveMotion.fastSpatial,
      builder: (context, top, _) => SpringBuilder(
        value: radius ?? (widget.last ? _outerRadius : _innerRadius),
        spring: ExpressiveMotion.fastSpatial,
        builder: (context, bottom, _) => SpringBuilder(
          value: widget.selected ? 1 : 0,
          spring: ExpressiveMotion.defaultEffects,
          builder: (context, selection, _) {
            final t = selection.clamp(0.0, 1.0);
            final content =
                Color.lerp(colors.onSurface, colors.onSecondaryContainer, t)!;
            final secondary = Color.lerp(
              colors.onSurfaceVariant,
              colors.onSecondaryContainer,
              t,
            )!;
            final shape = RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(math.max(top, 0)),
                bottom: Radius.circular(math.max(bottom, 0)),
              ),
            );
            final child = ListTileTheme(
              data: theme.listTileTheme.copyWith(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                iconColor: secondary,
                titleTextStyle: theme.textTheme.bodyLarge?.copyWith(
                  color: content,
                ),
                subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: secondary,
                ),
              ),
              child: interactive
                  ? InkWell(
                      onTap: widget.onTap,
                      onLongPress: widget.onLongPress,
                      statesController: _states,
                      customBorder: shape,
                      overlayColor: splitListOverlayColor(content),
                      child: widget.child,
                    )
                  : widget.child,
            );
            return Material(
              animationDuration: Duration.zero,
              color: Color.lerp(
                widget.color ?? colors.surfaceContainer,
                colors.secondaryContainer,
                t,
              ),
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: _SplitRowScope(
                states: _states,
                selection: t,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SplitRowScope extends InheritedWidget {
  const _SplitRowScope({
    required this.states,
    required this.selection,
    required super.child,
  });

  final WidgetStatesController states;
  final double selection;

  @override
  bool updateShouldNotify(_SplitRowScope oldWidget) =>
      oldWidget.selection != selection;
}

class SplitListGroup extends StatelessWidget {
  const SplitListGroup({
    super.key,
    required this.children,
    this.selectedIndex,
  });

  final List<Widget> children;
  final int? selectedIndex;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: splitListRowGap),
          SplitListRow(
            first: i == 0,
            last: i == children.length - 1,
            selected: selectedIndex == i,
            child: children[i],
          ),
        ],
      ],
    );
  }
}
