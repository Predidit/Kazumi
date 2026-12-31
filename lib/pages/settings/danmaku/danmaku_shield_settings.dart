import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/pages/my/my_controller.dart';
import 'package:kazumi/pages/settings/danmaku/danmaku_shield_editor.dart';

class DanmakuShieldSettings extends StatelessWidget {
  const DanmakuShieldSettings({super.key});

  @override
  Widget build(BuildContext context) => SettingsListPage(
        title: '关键词屏蔽',
        sections: [DanmakuShieldEditor(controller: inject<MyController>())],
      );
}
