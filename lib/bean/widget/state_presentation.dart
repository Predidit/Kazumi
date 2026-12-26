import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';
import 'package:material_new_shapes/material_new_shapes.dart';

class StateIconBadge extends StatelessWidget {
  const StateIconBadge({
    super.key,
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.backgroundColor,
    required this.foregroundColor,
    this.shape,
  });

  final IconData icon;
  final double size;
  final double iconSize;
  final Color backgroundColor;
  final Color foregroundColor;

  /// Defaults to [MaterialShapes.cookie4Sided].
  final RoundedPolygon? shape;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: ShapeBadge(
          shape: shape ?? MaterialShapes.cookie4Sided,
          size: size,
          color: backgroundColor,
          child: Icon(icon, size: iconSize, color: foregroundColor),
        ),
      );
}

class ShapeBadge extends StatelessWidget {
  const ShapeBadge({
    super.key,
    required this.shape,
    required this.size,
    required this.color,
    required this.child,
  });

  final RoundedPolygon shape;
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: _StateShapeClipper(shape),
        child: ColoredBox(
          color: color,
          child: SizedBox.square(
            dimension: size,
            child: Center(child: child),
          ),
        ),
      );
}

class _StateShapeClipper extends CustomClipper<Path> {
  const _StateShapeClipper(this.shape);

  final RoundedPolygon shape;
  static final _paths = Expando<Path>();

  @override
  Path getClip(Size size) => (_paths[shape] ??= shape.toPath())
      .transform(Matrix4.diagonal3Values(size.width, size.height, 1).storage);

  @override
  bool shouldReclip(_StateShapeClipper oldClipper) => oldClipper.shape != shape;
}

class StateActionButton extends StatelessWidget {
  const StateActionButton({
    super.key,
    required this.onPressed,
    required this.text,
    this.icon,
    this.reserveText,
  }) : _tonal = false;

  const StateActionButton.tonal({
    super.key,
    required this.onPressed,
    required this.text,
    this.icon,
    this.reserveText,
  }) : _tonal = true;

  final VoidCallback? onPressed;
  final String text;
  final IconData? icon;

  /// Reserves label space for a longer status without changing button size.
  final String? reserveText;
  final bool _tonal;

  /// Round at rest and squarer while pressed; [medium] is the 56dp size.
  static ButtonStyle styleOf(BuildContext context, {bool medium = false}) {
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(64, medium ? 56 : 48)),
      padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: medium ? 24 : 16, vertical: 12)),
      shape: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.pressed)
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(medium ? 12 : 8))
              : const StadiumBorder()),
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
    );
  }

  @override
  Widget build(BuildContext context) {
    final button = _tonal ? FilledButton.tonalIcon : FilledButton.icon;
    final label = Text(text, textAlign: TextAlign.center);
    return button(
      onPressed: onPressed,
      style: styleOf(context),
      icon: icon == null ? null : Icon(icon, size: 20),
      label: reserveText == null
          ? label
          : Stack(
              alignment: Alignment.center,
              children: [
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainState: true,
                  maintainAnimation: true,
                  child: Text(reserveText!, textAlign: TextAlign.center),
                ),
                label,
              ],
            ),
    );
  }
}

class MediumIconButton extends StatelessWidget {
  const MediumIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.foregroundColor,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton.filledTonal(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(56),
        visualDensity: VisualDensity.standard,
        backgroundColor: colors.surfaceContainerHigh,
        foregroundColor: foregroundColor ?? colors.onSurfaceVariant,
      ),
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}

/// Springs a button between the resting and pressed shapes of [style].
class SpringButtonShape extends StatefulWidget {
  const SpringButtonShape({
    super.key,
    required this.style,
    required this.builder,
  });

  final ButtonStyle style;
  final Widget Function(ButtonStyle style, WidgetStatesController states)
      builder;

  @override
  State<SpringButtonShape> createState() => _SpringButtonShapeState();
}

class _SpringButtonShapeState extends State<SpringButtonShape> {
  final _states = WidgetStatesController();
  bool _pressed = false;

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
        final pressed = _states.value.contains(WidgetState.pressed);
        if (pressed != _pressed) setState(() => _pressed = pressed);
      });

  @override
  Widget build(BuildContext context) {
    final shape = widget.style.shape!;
    final rest = shape.resolve(const {});
    final pressed = shape.resolve(const {WidgetState.pressed});
    return SpringBuilder(
      value: _pressed ? 1 : 0,
      spring: ExpressiveMotion.fastSpatial,
      builder: (context, press, _) => widget.builder(
        widget.style.copyWith(
          shape:
              WidgetStatePropertyAll(OutlinedBorder.lerp(rest, pressed, press)),
          animationDuration: Duration.zero,
        ),
        _states,
      ),
    );
  }
}
