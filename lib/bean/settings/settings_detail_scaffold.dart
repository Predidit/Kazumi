import 'package:flutter/material.dart';
import 'package:kazumi/bean/appbar/sys_app_bar.dart';

class SettingsPaneScope extends InheritedWidget {
  const SettingsPaneScope({
    super.key,
    required this.embedded,
    required this.showBackButton,
    required this.onBack,
    required super.child,
  });

  final bool embedded;
  final bool showBackButton;
  final VoidCallback onBack;

  static SettingsPaneScope? of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SettingsPaneScope>();
  }

  bool hasBackButton(BuildContext context) =>
      !embedded ||
      showBackButton ||
      (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);

  @override
  bool updateShouldNotify(SettingsPaneScope oldWidget) {
    return embedded != oldWidget.embedded ||
        showBackButton != oldWidget.showBackButton ||
        onBack != oldWidget.onBack;
  }
}

class SettingsDetailScaffold extends StatelessWidget {
  const SettingsDetailScaffold({
    super.key,
    required this.title,
    required this.body,
  });

  final Widget title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final scope = SettingsPaneScope.of(context);
    final PreferredSizeWidget appBar;

    final backButton = IconButton(
      icon: const Icon(Icons.arrow_back),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: scope?.onBack ?? () => Navigator.maybePop(context),
    );

    if (scope != null && scope.embedded) {
      final showBack = scope.hasBackButton(context);
      appBar = AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        centerTitle: false,
        toolbarHeight: 64,
        titleSpacing: showBack ? 0 : null,
        leading: showBack ? backButton : null,
        title: title,
      );
    } else {
      appBar = SysAppBar(
        toolbarHeight: 64,
        title: title,
        titleSpacing: scope == null ? null : 0,
        leading: scope == null ? null : backButton,
      );
    }

    // Keep routed panes opaque during transitions.
    return Scaffold(appBar: appBar, body: body);
  }
}
