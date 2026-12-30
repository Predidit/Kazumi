import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/pages/my/my_controller.dart';
import 'package:kazumi/pages/settings/danmaku/danmaku_shield_editor.dart';

class DanmakuShieldSettings extends StatelessWidget {
  const DanmakuShieldSettings({super.key});

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const Text('关键词屏蔽'),
        actions: settingsDetailActions(context),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: DanmakuShieldEditor(controller: inject<MyController>()),
            ),
          ),
        ),
      );
}
