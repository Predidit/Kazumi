import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/expressive_motion.dart';

class FabMenuItem {
  const FabMenuItem({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
}

class FabMenu extends StatefulWidget {
  const FabMenu({super.key, required this.tooltip, required this.items});

  final String tooltip;
  final List<FabMenuItem> items;

  @override
  State<FabMenu> createState() => _FabMenuState();
}

class _FabMenuState extends State<FabMenu> {
  bool _open = false;

  void _setOpen(bool open) {
    if (open != _open) setState(() => _open = open);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _setOpen(false);
      },
      child: TapRegion(
        consumeOutsideTaps: _open,
        onTapOutside: _open ? (_) => _setOpen(false) : null,
        child: SpringBuilder(
          value: _open ? 1 : 0,
          spring: ExpressiveMotion.defaultSpatial,
          builder: (context, spring, _) {
            final open = spring.clamp(0.0, 1.0);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (open > 0.01) ...[
                  for (var i = 0; i < widget.items.length; i++)
                    _buildItem(
                      context,
                      widget.items[i],
                      _itemProgress(open, i),
                    ),
                  const SizedBox(height: 4),
                ],
                Material(
                  color: Color.lerp(
                    colors.primaryContainer,
                    colors.primary,
                    open,
                  ),
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16 + 12 * open),
                  clipBehavior: Clip.antiAlias,
                  child: Tooltip(
                    message: _open ? '收起' : widget.tooltip,
                    child: InkWell(
                      onTap: () => _setOpen(!_open),
                      child: SizedBox.square(
                        dimension: 56,
                        child: Transform.rotate(
                          angle: spring * math.pi / 4,
                          child: Icon(
                            Icons.add_rounded,
                            color: Color.lerp(
                              colors.onPrimaryContainer,
                              colors.onPrimary,
                              open,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  double _itemProgress(double open, int index) {
    const stagger = 0.15;
    final delay = stagger * (widget.items.length - 1 - index);
    final span = 1 - stagger * (widget.items.length - 1);
    return ((open - delay) / span).clamp(0, 1);
  }

  Widget _buildItem(BuildContext context, FabMenuItem item, double progress) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      widthFactor: 1,
      heightFactor: progress,
      child: Opacity(
        opacity: progress,
        child: Transform.scale(
          scaleX: 0.4 + 0.6 * progress,
          alignment: AlignmentDirectional.centerEnd.resolve(
            Directionality.of(context),
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(56, 56),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                shape: const StadiumBorder(),
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                textStyle: Theme.of(context).textTheme.titleMedium,
                elevation: 3,
              ),
              onPressed: () {
                _setOpen(false);
                item.onPressed();
              },
              icon: Icon(item.icon, size: 24),
              label: Text(item.label),
            ),
          ),
        ),
      ),
    );
  }
}
