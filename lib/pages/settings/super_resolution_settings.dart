import 'dart:io';

import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/services/storage/storage.dart';

class SuperResolutionSettings extends StatefulWidget {
  const SuperResolutionSettings({super.key});

  @override
  State<SuperResolutionSettings> createState() =>
      _SuperResolutionSettingsState();
}

class _SuperResolutionSettingsState extends State<SuperResolutionSettings> {
  late SuperResolutionMode superResolutionMode;
  late SuperResolutionShader superResolutionShader;

  @override
  void initState() {
    super.initState();
    superResolutionMode = SuperResolutionMode.fromStorageValue(
      GStorage.getSetting<int>(SettingsKeys.defaultSuperResolutionMode),
    );
    superResolutionShader = SuperResolutionShader.fromStorageValue(
      GStorage.getSetting<int>(SettingsKeys.superResolutionShader),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint =
        Text(Platform.isAndroid ? '需要开启硬件解码，仍不生效时将视频渲染器切换为 gpu' : '需要开启硬件解码');
    return SettingsDetailScaffold(
      title: const Text('超分辨率'),
      actions: settingsDetailActions(context),
      body: SettingsList(
        maxWidth: 1000,
        sections: [
          SettingsSection(
            bottomInfo: SuperResolutionShader.selectable ? null : hint,
            tiles: [
              for (final mode in SuperResolutionMode.values)
                SettingsTile<SuperResolutionMode>.radioTile(
                  title: Text(mode.label),
                  description:
                      mode.description == null ? null : Text(mode.description!),
                  radioValue: mode,
                  groupValue: superResolutionMode,
                  onChanged: (SuperResolutionMode? value) {
                    if (value == null) return;
                    GStorage.putSetting<int>(
                      SettingsKeys.defaultSuperResolutionMode,
                      value.storageValue,
                    );
                    setState(() {
                      superResolutionMode = value;
                    });
                  },
                ),
            ],
          ),
          if (SuperResolutionShader.selectable)
            SettingsSection(
              title: const Text('着色器'),
              bottomInfo: hint,
              tiles: [
                for (final shader in SuperResolutionShader.values)
                  SettingsTile<SuperResolutionShader>.radioTile(
                    title: Text(shader.label),
                    description: Text(shader.description),
                    radioValue: shader,
                    groupValue: superResolutionShader,
                    onChanged: (SuperResolutionShader? value) {
                      if (value == null) return;
                      GStorage.putSetting<int>(
                        SettingsKeys.superResolutionShader,
                        value.storageValue,
                      );
                      setState(() {
                        superResolutionShader = value;
                      });
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
