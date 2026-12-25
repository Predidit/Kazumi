import 'package:flutter/material.dart';

class FloatingToolbar extends StatelessWidget {
  const FloatingToolbar({
    super.key,
    required this.children,
    this.vibrant = false,
  });

  final List<Widget> children;
  final bool vibrant;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = vibrant
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    return Material(
      color: vibrant ? colors.primaryContainer : colors.surfaceContainerHighest,
      shape: const StadiumBorder(),
      elevation: 3,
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
              padding: const EdgeInsets.symmetric(horizontal: 8),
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

class FloatingToolbarTab extends StatelessWidget {
  const FloatingToolbarTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: const StadiumBorder(),
          backgroundColor: selected
              ? colors.primaryContainer
              : Colors.transparent,
          foregroundColor: selected
              ? colors.onPrimaryContainer
              : colors.onSurfaceVariant,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}
