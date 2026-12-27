import 'package:flutter/material.dart';

import 'package:kazumi/bean/settings/settings_large_app_bar.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';

enum _TileKind { plain, toggle, radio }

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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            sliver: SliverList.separated(
              itemCount: sections.length,
              separatorBuilder: (_, _) => const SizedBox(height: 24),
              itemBuilder: (context, index) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: sections[index],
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
  });

  final List<Widget> tiles;
  final Widget? title;
  final Widget? bottomInfo;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SectionHeader(title: title!),
          ),
        SplitListGroup(children: tiles),
        if (bottomInfo != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: DefaultTextStyle.merge(
              style: textTheme.bodySmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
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
    return RadioGroup<T>(
      groupValue: groupValue,
      onChanged: onChanged,
      child: SettingsSection(
        title: title,
        tiles: tiles,
        bottomInfo: bottomInfo,
      ),
    );
  }
}

Color _disabledOn(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);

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
        constraints: BoxConstraints(minHeight: twoLine ? 72 : 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle.merge(
          style: textTheme.bodyLarge
              ?.copyWith(color: disabled ?? colorScheme.onSurface),
          child: title,
        ),
        if (description != null)
          DefaultTextStyle.merge(
            style: textTheme.bodyMedium
                ?.copyWith(color: disabled ?? colorScheme.onSurfaceVariant),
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
  Widget build(BuildContext context) => DefaultTextStyle.merge(
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: enabled
              ? Theme.of(context).colorScheme.onSurfaceVariant
              : _disabledOn(context),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        child: child,
      );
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
      child: SettingsTileFrame(
        twoLine: description != null,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 18,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: 12),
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
            const SizedBox(width: 12),
            SizedBox(
              width: 24,
              child: Icon(
                external
                    ? Icons.open_in_new_rounded
                    : Icons.chevron_right_rounded,
                size: external ? 20 : 24,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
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
  });

  final Widget title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _TileLabel(title: title)),
                const SizedBox(width: 12),
                _TileValue(child: Text(valueLabel)),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackShape: const _EndStopTrackShape(),
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(
                value: value,
                min: min,
                max: max,
                divisions: divisions,
                showValueIndicator: ShowValueIndicator.never,
                padding: EdgeInsets.zero,
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      );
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

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: _tapHandler(context),
        statesController: SplitListRow.statesOf(context),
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
                const SizedBox(width: 12),
                _TileValue(enabled: enabled, child: value!),
              ],
              if (trailing != null) ...[
                SizedBox(width: value == null ? 12 : 4),
                IconTheme.merge(
                  data: IconThemeData(
                    color: enabled
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : _disabledOn(context),
                  ),
                  child: trailing!,
                ),
              ],
              if (_kind == _TileKind.toggle) ...[
                const SizedBox(width: 12),
                Switch(
                  value: initialValue ?? false,
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: enabled ? onToggle : null,
                ),
              ],
              if (_kind == _TileKind.radio) ...[
                const SizedBox(width: 12),
                SizedBox.square(
                  dimension: 20,
                  child: Radio<T>(value: radioValue as T, enabled: enabled),
                ),
              ],
            ],
          ),
        ),
      );
}
