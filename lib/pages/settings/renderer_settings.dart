import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';

class RendererSettings extends StatefulWidget {
  const RendererSettings({super.key});

  @override
  State<RendererSettings> createState() => _RendererSettingsState();
}

class _RendererSettingsState extends State<RendererSettings> {
  late String _renderer =
      GStorage.getSetting(SettingsKeys.androidVideoRenderer);

  @override
  Widget build(BuildContext context) {
    return SettingsDetailScaffold(
      title: const Text('视频渲染器'),
      actions: settingsDetailActions(context),
      body: SettingsList(
        maxWidth: 1000,
        sections: [
          SettingsSection(
            tiles: androidVideoRenderersList.entries
                .map((e) => SettingsTile<String>.radioTile(
                      title: Text(e.key),
                      description: Text(e.value),
                      radioValue: e.key,
                      groupValue: _renderer,
                      onChanged: (String? value) {
                        if (value != null) {
                          GStorage.putSetting<String>(
                              SettingsKeys.androidVideoRenderer, value);
                          setState(() {
                            _renderer = value;
                          });
                        }
                      },
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}
