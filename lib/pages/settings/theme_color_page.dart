import 'dart:math' as math;

import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/bean/settings/theme_provider.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

class ThemeColorPage extends StatefulWidget {
  const ThemeColorPage({super.key});

  @override
  State<ThemeColorPage> createState() => _ThemeColorPageState();
}

class _ThemeColorPageState extends State<ThemeColorPage> {
  static const _gap = 8.0;

  Brightness? _brightness;
  late List<ColorScheme> _seedSchemes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (brightness == _brightness) return;
    _brightness = brightness;
    _seedSchemes = [
      for (final seed in themeSeeds)
        ColorScheme.fromSeed(seedColor: seed.color, brightness: brightness),
    ];
  }

  Future<void> _useSystem() async {
    final provider = context.read<ThemeProvider>();
    await GStorage.putSetting(SettingsKeys.useDynamicColor, true);
    provider.refresh();
  }

  Future<void> _useSeed(Color color) async {
    final provider = context.read<ThemeProvider>();
    await GStorage.putSetting(
      SettingsKeys.themeColor,
      color == defaultThemeSeed
          ? 'default'
          : color.toARGB32().toRadixString(16),
    );
    await GStorage.putSetting(SettingsKeys.useDynamicColor, false);
    provider.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ThemeProvider>();
    final systemScheme = provider.systemScheme(Theme.of(context).brightness);
    final seed = provider.useDynamicColor
        ? null
        : provider.seedColor.toARGB32();

    final labelGrowth = math.max(
      0.0,
      MediaQuery.textScalerOf(context).scale(20) - 20,
    );

    return SettingsDetailScaffold(
      title: const Text('配色方案'),
      actions: settingsDetailActions(context),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 520;
                final columns = compact ? 3 : 5;
                final cell =
                    (constraints.maxWidth - _gap * (columns - 1)) / columns;
                final height = cell * 1.1 + labelGrowth;

                final system = systemScheme == null
                    ? null
                    : _SchemeCard(
                        label: systemSchemeLabel,
                        scheme: systemScheme,
                        selected: provider.useDynamicColor,
                        axis: compact ? Axis.horizontal : Axis.vertical,
                        onTap: _useSystem,
                      );
                final cards = [
                  if (system != null && !compact) system,
                  for (final (i, option) in themeSeeds.indexed)
                    _SchemeCard(
                      label: option.label,
                      scheme: _seedSchemes[i],
                      selected: option.color.toARGB32() == seed,
                      onTap: () => _useSeed(option.color),
                    ),
                ];
                return Column(
                  spacing: _gap,
                  children: [
                    if (system != null && compact)
                      SizedBox(height: 88 + labelGrowth, child: system),
                    for (var row = 0; row < cards.length; row += columns)
                      SizedBox(
                        height: height,
                        child: Row(
                          spacing: _gap,
                          children: [
                            for (var i = row; i < row + columns; i++)
                              Expanded(
                                child: i < cards.length
                                    ? cards[i]
                                    : const SizedBox.shrink(),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SchemeCard extends StatefulWidget {
  const _SchemeCard({
    required this.label,
    required this.scheme,
    required this.selected,
    required this.onTap,
    this.axis = Axis.vertical,
  });

  final String label;
  final ColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;
  final Axis axis;

  @override
  State<_SchemeCard> createState() => _SchemeCardState();
}

class _SchemeCardState extends State<_SchemeCard> {
  static const _restRadius = 16.0;
  static const _hoveredRadius = 20.0;
  static const _activeRadius = 28.0;

  final _states = WidgetStatesController();
  double _interactionRadius = _restRadius;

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
    final radius =
        states.contains(WidgetState.pressed) ||
            states.contains(WidgetState.focused)
        ? _activeRadius
        : states.contains(WidgetState.hovered)
        ? _hoveredRadius
        : _restRadius;
    if (radius != _interactionRadius) {
      setState(() => _interactionRadius = radius);
    }
  });

  Widget _block(Color color, {Widget? child}) => Ink(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: SizedBox.expand(child: child),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final primary = _block(
      scheme.primary,
      child: Stack(
        children: [
          Positioned(
            left: 12,
            right: 12,
            bottom: 8,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.bottomLeft,
              child: Text(
                widget.label,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(color: scheme.onPrimary),
              ),
            ),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: SpringBuilder(
              value: widget.selected ? 1 : 0,
              spring: ExpressiveMotion.fastSpatial,
              builder: (context, scale, child) =>
                  Transform.scale(scale: math.max(scale, 0), child: child),
              child: StateIconBadge(
                icon: Icons.check_rounded,
                size: 32,
                iconSize: 20,
                shape: MaterialShapes.cookie9Sided,
                backgroundColor: scheme.onPrimary,
                foregroundColor: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
    final accents = Row(
      spacing: 2,
      children: [
        Expanded(child: _block(scheme.primaryContainer)),
        Expanded(child: _block(scheme.tertiaryContainer)),
      ],
    );

    return Semantics(
      container: true,
      inMutuallyExclusiveGroup: true,
      checked: widget.selected,
      child: SpringBuilder(
        value: widget.selected ? _activeRadius : _interactionRadius,
        spring: ExpressiveMotion.fastSpatial,
        builder: (context, radius, child) => Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(math.max(radius, 0)),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
        child: InkWell(
          onTap: widget.onTap,
          statesController: _states,
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => scheme.onPrimary.withValues(
              alpha:
                  states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.focused)
                  ? 0.1
                  : 0.08,
            ),
          ),
          child: Flex(
            direction: widget.axis,
            spacing: 2,
            children: [
              Expanded(flex: 2, child: primary),
              Expanded(child: accents),
            ],
          ),
        ),
      ),
    );
  }
}
