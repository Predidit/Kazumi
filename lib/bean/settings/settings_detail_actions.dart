import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/utils/device.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

/// Builds [SettingsDetailScaffold.actions] and appends the frameless desktop
/// close button when the detail page owns the top-right corner of the window.
List<Widget> settingsDetailActions(
  BuildContext context, [
  List<Widget> actions = const [],
]) {
  final showClose = !SettingsPaneScope.isEmbedded(context) &&
      isDesktop() &&
      !DesktopWindowConfig.showWindowButton;
  return [
    ...actions,
    if (showClose) CloseButton(onPressed: () => windowManager.close()),
  ];
}
