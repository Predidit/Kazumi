import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/utils/constants.dart';

enum _TileKind { plain, toggle, radio }

// Material 3 Expressive list & control tokens aligned with card_settings_ui.
const double _tileMinHeight = 72;
const double _tileHorizontalPadding = 16;
const double _tileVerticalPadding = 10;
const double _tileBetweenSpace = 12;
const double _tileIconSize = 24;
const double _disabledOpacity = 0.38;
const double _switchWidth = 52;
const double _switchHeight = 32;
const double _controlSplashRadius = 20;
const double _radioStrokeWidth = 2;
const double _radioDotRadius = 5;
const double _sliderTrackHeight = 16;
const double _sliderHandleWidth = 4;
const double _sliderTrackGap = 8;

class SettingsListPage extends StatelessWidget {
  const SettingsListPage({
    super.key,
    required this.title,
    required this.sections,
    this.subtitle,
    this.onReset,
    this.floatingActionButton,
  });

  final String title;
  final String? subtitle;
  final List<Widget> sections;
  final VoidCallback? onReset;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: CustomScrollView(slivers: [
          SettingsLargeAppBar(title: title, subtitle: subtitle, actions: [
            if (onReset != null)
              IconButton(
                icon: const Icon(Icons.settings_backup_restore_rounded),
                tooltip: '恢复默认',
                onPressed: onReset,
              ),
          ]),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
            sliver: SliverList.separated(
              itemCount: sections.length,
              separatorBuilder: (_, _) => const SizedBox(height: 16),
              itemBuilder: (context, index) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: SizedBox(
                    width: double.infinity,
                    child: sections[index],
                  ),
                ),
              ),
            ),
          ),
        ]),
        floatingActionButton: floatingActionButton,
      );
}

class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.tiles,
    this.title,
    this.bottomInfo,
    this.selectedIndex,
  });

  final List<Widget> tiles;
  final Widget? title;
  final Widget? bottomInfo;
  final int? selectedIndex;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.all(10),
            child: Semantics(
              header: true,
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w500,
                ),
                child: title!,
              ),
            ),
          ),
        SplitListGroup(selectedIndex: selectedIndex, children: tiles),
        if (bottomInfo != null)
          Padding(
            padding: const EdgeInsets.all(10),
            child: DefaultTextStyle.merge(
              style: TextStyle(
                fontSize: 13,
                color: theme.hintColor,
                fontWeight: FontWeight.w500,
              ),
              child: bottomInfo!,
            ),
          ),
      ],
    );
  }
}

class SettingsRadioSection<T> extends StatelessWidget {
  const SettingsRadioSection({
    super.key,
    required this.groupValue,
    required this.onChanged,
    required this.tiles,
    this.title,
    this.bottomInfo,
  });

  final T? groupValue;
  final ValueChanged<T?> onChanged;
  final List<Widget> tiles;
  final Widget? title;
  final Widget? bottomInfo;

  @override
  Widget build(BuildContext context) {
    int? selectedIndex;
    for (int i = 0; i < tiles.length; i++) {
      final tile = tiles[i];
      if (tile is SettingsTile<T> && tile.isRadioSelected(groupValue)) {
        selectedIndex = i;
        break;
      }
    }
    return RadioGroup<T>(
      groupValue: groupValue,
      onChanged: onChanged,
      child: SettingsSection(
        title: title,
        tiles: tiles,
        bottomInfo: bottomInfo,
        selectedIndex: selectedIndex,
      ),
    );
  }
}

Color _disabledOn(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: _disabledOpacity);

class SettingsTileFrame extends StatelessWidget {
  const SettingsTileFrame({
    super.key,
    required this.child,
    this.twoLine = false,
  });

  final Widget child;
  final bool twoLine;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _tileMinHeight),
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: _tileHorizontalPadding,
            vertical: _tileVerticalPadding,
          ),
          child: child,
        ),
      );
}

class _TileLabel extends StatelessWidget {
  const _TileLabel({
    required this.title,
    this.description,
    this.enabled = true,
  });

  final Widget title;
  final Widget? description;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disabled = enabled ? null : _disabledOn(context);
    final titleColor =
        disabled ?? SplitListRow.contentColorOf(context, colorScheme.onSurface);
    final descColor = disabled ??
        SplitListRow.contentColorOf(context, colorScheme.onSurfaceVariant);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle.merge(
          style: textTheme.bodyLarge?.copyWith(color: titleColor),
          child: title,
        ),
        if (description != null)
          DefaultTextStyle.merge(
            style: textTheme.bodyMedium?.copyWith(color: descColor),
            child: description!,
          ),
      ],
    );
  }
}

class _TileValue extends StatelessWidget {
  const _TileValue({required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = enabled
        ? SplitListRow.contentColorOf(
            context, theme.colorScheme.onSurfaceVariant)
        : _disabledOn(context);
    return DefaultTextStyle.merge(
      style: theme.textTheme.labelLarge?.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      child: child,
    );
  }
}

class SettingsCategoryTile extends StatelessWidget {
  const SettingsCategoryTile({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.description,
    this.external = false,
  });

  final IconData icon;
  final String title;
  final String? description;
  final bool external;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      statesController: SplitListRow.statesOf(context),
      mouseCursor: SystemMouseCursors.click,
      overlayColor: splitListOverlayColor(colorScheme.onSurface),
      child: SettingsTileFrame(
        twoLine: description != null,
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: _tileIconSize,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: _tileBetweenSpace),
            Expanded(
              child: _TileLabel(
                title: Text(title),
                description: description == null
                    ? null
                    : Text(
                        description!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
            ),
            if (external) ...[
              const SizedBox(width: _tileBetweenSpace),
              Icon(
                Icons.open_in_new_rounded,
                size: 20,
                semanticLabel: '外部链接',
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Keeps the end stop that Flutter drops for a slider with divisions.
class _EndStopTrackShape extends GappedSliderTrackShape {
  const _EndStopTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) =>
      super.paint(
        context,
        offset,
        parentBox: parentBox,
        sliderTheme: sliderTheme,
        enableAnimation: enableAnimation,
        textDirection: textDirection,
        thumbCenter: thumbCenter,
        secondaryOffset: secondaryOffset,
        isEnabled: isEnabled,
        additionalActiveTrackHeight: additionalActiveTrackHeight,
      );
}

class SettingsSliderTile extends StatelessWidget {
  const SettingsSliderTile({
    super.key,
    required this.title,
    required this.value,
    required this.valueLabel,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.showStops = false,
  });

  final Widget title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final bool showStops;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final showDiscreteStops = showStops && divisions != null;
    final sliderTheme = SliderTheme.of(context).copyWith(
      // ignore: deprecated_member_use
      year2023: false,
      trackHeight: _sliderTrackHeight,
      trackGap: _sliderTrackGap,
      overlayShape: SliderComponentShape.noOverlay,
      trackShape: showDiscreteStops
          ? const GappedSliderTrackShape()
          : const _EndStopTrackShape(),
      tickMarkShape: showDiscreteStops
          ? const RoundSliderTickMarkShape(tickMarkRadius: 2)
          : SliderTickMarkShape.noTickMark,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _tileMinHeight),
      child: Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: _tileHorizontalPadding,
          vertical: _tileVerticalPadding,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _TileLabel(title: title)),
                const SizedBox(width: _tileBetweenSpace),
                _TileValue(child: Text(valueLabel)),
              ],
            ),
            SliderTheme(
              data: sliderTheme,
              child: Slider(
                value: value,
                min: min,
                max: max,
                divisions: divisions,
                showValueIndicator: ShowValueIndicator.never,
                padding: const EdgeInsets.symmetric(
                  horizontal: _sliderHandleWidth / 2,
                ),
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsTile<T> extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.title,
    this.description,
    this.trailing,
    this.value,
    this.onPressed,
    this.enabled = true,
  })  : _kind = _TileKind.plain,
        onToggle = null,
        initialValue = null,
        radioValue = null;

  /// Row taps pass null to [onToggle]; switch gestures pass the new value.
  const SettingsTile.switchTile({
    super.key,
    required this.title,
    required this.initialValue,
    required this.onToggle,
    this.description,
    this.enabled = true,
  })  : _kind = _TileKind.toggle,
        trailing = null,
        value = null,
        onPressed = null,
        radioValue = null;

  const SettingsTile.radioTile({
    super.key,
    required this.title,
    required T this.radioValue,
    this.description,
    this.enabled = true,
  })  : _kind = _TileKind.radio,
        trailing = null,
        value = null,
        onPressed = null,
        onToggle = null,
        initialValue = null;

  final Widget title;

  final Widget? description;
  final Widget? trailing;
  final Widget? value;
  final void Function(BuildContext context)? onPressed;
  final void Function(bool? value)? onToggle;
  final bool? initialValue;
  final T? radioValue;
  final bool enabled;
  final _TileKind _kind;

  bool isRadioSelected(Object? groupValue) =>
      _kind == _TileKind.radio && radioValue == groupValue;

  VoidCallback? _tapHandler(BuildContext context) {
    if (!enabled) {
      return null;
    }
    switch (_kind) {
      case _TileKind.plain:
        return onPressed == null ? null : () => onPressed!(context);
      case _TileKind.toggle:
        return onToggle == null ? null : () => onToggle!(null);
      case _TileKind.radio:
        final registry = RadioGroup.maybeOf<T>(context);
        return registry == null ? null : () => registry.onChanged(radioValue);
    }
  }

  Widget _buildRadio(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Radio<T>(
      value: radioValue as T,
      enabled: enabled,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
      splashRadius: _controlSplashRadius,
      innerRadius: const WidgetStatePropertyAll(_radioDotRadius),
      side: WidgetStateBorderSide.resolveWith((states) {
        final color = states.contains(WidgetState.disabled)
            ? cs.onSurface.withValues(alpha: _disabledOpacity)
            : states.contains(WidgetState.selected)
                ? cs.primary
                : (states.contains(WidgetState.pressed) ||
                        states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.focused))
                    ? cs.onSurface
                    : cs.onSurfaceVariant;
        return BorderSide(
          color: color,
          width: _radioStrokeWidth,
          strokeAlign: BorderSide.strokeAlignOutside,
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tapHandler = _tapHandler(context);
    final contentColor = enabled
        ? SplitListRow.contentColorOf(context, cs.onSurface)
        : _disabledOn(context);
    final secondaryColor = enabled
        ? SplitListRow.contentColorOf(context, cs.onSurfaceVariant)
        : _disabledOn(context);

    return InkWell(
      onTap: tapHandler,
      statesController: SplitListRow.statesOf(context),
      mouseCursor: tapHandler != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      overlayColor: splitListOverlayColor(contentColor),
      child: SettingsTileFrame(
        twoLine: description != null,
        child: Row(
          children: [
            Expanded(
              child: _TileLabel(
                title: title,
                description: description,
                enabled: enabled,
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: _tileBetweenSpace),
              _TileValue(enabled: enabled, child: value!),
            ],
            if (trailing != null) ...[
              SizedBox(width: value == null ? _tileBetweenSpace : 4),
              IconTheme.merge(
                data: IconThemeData(
                  color: secondaryColor,
                  size: _tileIconSize,
                ),
                child: trailing!,
              ),
            ],
            if (_kind == _TileKind.toggle) ...[
              const SizedBox(width: _tileBetweenSpace),
              SizedBox(
                width: _switchWidth,
                height: _switchHeight,
                child: OverflowBox(
                  minWidth: _switchWidth,
                  maxWidth: _switchWidth,
                  minHeight: 40,
                  maxHeight: 40,
                  child: Switch(
                    thumbIcon: switchTheme2024.thumbIcon,
                    value: initialValue ?? false,
                    padding: EdgeInsets.zero,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    splashRadius: _controlSplashRadius,
                    onChanged: enabled ? onToggle : null,
                  ),
                ),
              ),
            ],
            if (_kind == _TileKind.radio) ...[
              const SizedBox(width: _tileBetweenSpace),
              _buildRadio(context),
            ],
          ],
        ),
      ),
    );
  }
}
