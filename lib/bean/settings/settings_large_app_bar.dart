import 'package:flutter/material.dart';
import 'package:kazumi/bean/appbar/drag_to_move_bar.dart';
import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/utils/device.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

class SettingsLargeAppBar extends StatelessWidget {
  const SettingsLargeAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.searchField,
    this.showWindowButton = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Replaces the titles and keeps the bar collapsed.
  final Widget? searchField;

  /// False when another pane holds the top right corner of the window.
  final bool showWindowButton;

  static const _toolbarHeight = 64.0;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final scope = SettingsPaneScope.of(context);
    final embedded = scope?.embedded ?? false;
    final showBack = scope?.hasBackButton(context) ?? true;
    final showClose =
        showWindowButton &&
        !embedded &&
        isDesktop() &&
        !DesktopWindowConfig.showWindowButton;
    final topOffset = embedded ? 0.0 : EmbeddedNativeControlArea.offset;
    final toolbarHeight = _toolbarHeight + topOffset;
    final expandedHeight =
        ((subtitle != null ? 144.0 : 128.0) * scale.clamp(1.0, 2.0)) +
        topOffset;
    final small = embedded || searchField != null;
    Widget control(Widget child) =>
        EmbeddedNativeControlArea(requireOffset: !embedded, child: child);
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      scrolledUnderElevation: 0,
      backgroundColor: embedded
          ? Theme.of(context).scaffoldBackgroundColor
          : null,
      centerTitle: false,
      systemOverlayStyle: SysAppBar.overlayStyleOf(context),
      toolbarHeight: toolbarHeight,
      expandedHeight: small ? toolbarHeight : expandedHeight,
      leading: showBack
          ? control(
              Center(
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: scope?.onBack ?? () => Navigator.maybePop(context),
                ),
              ),
            )
          : null,
      titleSpacing: showBack ? 0 : null,
      title: control(
        searchField ??
            DragToMoveArea(
              child: SizedBox(
                width: double.infinity,
                child: _CollapseFade(
                  showCollapsed: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title),
                      if (embedded && subtitle != null)
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ),
      actions: [
        for (final action in actions) control(action),
        if (showClose) CloseButton(onPressed: () => windowManager.close()),
        if (searchField == null || showClose)
          const SizedBox(width: 8)
        else if (!embedded)
          const SizedBox(width: 16),
      ],
      flexibleSpace: small
          ? null
          : DragToMoveArea(
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.bottomLeft,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: _CollapseFade(
                    showCollapsed: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.headlineMedium?.copyWith(
                              fontSize: 30,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _CollapseFade extends StatelessWidget {
  const _CollapseFade({required this.showCollapsed, required this.child});

  final bool showCollapsed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final settings = context
        .dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    if (settings == null) return child;
    final range = settings.maxExtent - settings.minExtent;
    final t = range <= 0
        ? 1.0
        : 1 - ((settings.currentExtent - settings.minExtent) / range);
    final opacity = showCollapsed ? (t - 0.6) / 0.4 : 1 - t / 0.6;
    return ExcludeSemantics(
      excluding: opacity <= 0,
      child: Opacity(opacity: opacity.clamp(0, 1), child: child),
    );
  }
}
