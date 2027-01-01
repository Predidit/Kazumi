import 'dart:io';

import 'package:kazumi/services/platform/desktop_window_state_service.dart';
import 'package:kazumi/services/platform/tray_service.dart';

class AppExit {
  AppExit._();

  static Future<Never> quit() async {
    try {
      await DesktopWindowStateService.instance.flushPendingSave();
      await TrayService.dispose();
    } finally {
      exit(0);
    }
  }
}
