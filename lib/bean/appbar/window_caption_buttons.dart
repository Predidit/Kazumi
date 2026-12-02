import 'dart:io';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// Windows-style minimize / maximize-restore / close buttons for the
/// frameless (hidden title bar) window mode.
///
/// On macOS the native traffic lights are used instead, so this renders
/// nothing there.
class WindowCaptionButtons extends StatefulWidget {
  const WindowCaptionButtons({
    super.key,
    this.height = 40,
    this.showTooltips = true,
  });

  final double height;

  /// Tooltips need an Overlay ancestor; off when used above the Navigator.
  final bool showTooltips;

  @override
  State<WindowCaptionButtons> createState() => _WindowCaptionButtonsState();
}

class _WindowCaptionButtonsState extends State<WindowCaptionButtons>
    with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    if (Platform.isMacOS) return;
    windowManager.addListener(this);
    windowManager.isMaximized().then((value) {
      if (mounted) setState(() => _maximized = value);
    });
  }

  @override
  void dispose() {
    if (!Platform.isMacOS) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  void onWindowRestore() async {
    final value = await windowManager.isMaximized();
    if (mounted) setState(() => _maximized = value);
  }

  Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isMacOS) return const SizedBox.shrink();
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _CaptionButton(
          tooltip: '最小化',
          showTooltip: widget.showTooltips,
          height: widget.height,
          icon: Icons.horizontal_rule_rounded,
          iconSize: 16,
          color: onSurface,
          onPressed: () => windowManager.minimize(),
        ),
        _CaptionButton(
          tooltip: _maximized ? '还原' : '最大化',
          showTooltip: widget.showTooltips,
          height: widget.height,
          icon: _maximized
              ? Icons.filter_none_rounded
              : Icons.crop_square_rounded,
          iconSize: _maximized ? 13 : 16,
          color: onSurface,
          onPressed: _toggleMaximize,
        ),
        _CaptionButton(
          tooltip: '关闭',
          showTooltip: widget.showTooltips,
          height: widget.height,
          icon: Icons.close_rounded,
          iconSize: 18,
          color: onSurface,
          hoverColor: const Color(0xFFE81123),
          hoverIconColor: Colors.white,
          // Goes through the app's close handler (tray / confirm dialog).
          onPressed: () => windowManager.close(),
        ),
      ],
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.tooltip,
    required this.height,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.onPressed,
    this.showTooltip = true,
    this.hoverColor,
    this.hoverIconColor,
  });

  final String tooltip;
  final double height;
  final IconData icon;
  final double iconSize;
  final Color color;
  final VoidCallback onPressed;
  final bool showTooltip;
  final Color? hoverColor;
  final Color? hoverIconColor;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final hoverBg = widget.hoverColor ?? widget.color.withValues(alpha: 0.08);
    final bg = _pressed
        ? (widget.hoverColor?.withValues(alpha: 0.8) ??
            widget.color.withValues(alpha: 0.14))
        : _hover
            ? hoverBg
            : Colors.transparent;
    final iconColor =
        (_hover || _pressed) && widget.hoverIconColor != null
            ? widget.hoverIconColor!
            : widget.color;
    final button = Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTapUp: (_) => setState(() => _pressed = false),
            onTap: widget.onPressed,
            // Swallow drags so the surrounding drag-to-move area does not
            // start moving the window from a button.
            onPanStart: (_) {},
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: 46,
              height: widget.height,
              color: bg,
              alignment: Alignment.center,
              child: Icon(widget.icon, size: widget.iconSize, color: iconColor),
            ),
          ),
        ),
    );
    if (!widget.showTooltip) return button;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: button,
    );
  }
}
