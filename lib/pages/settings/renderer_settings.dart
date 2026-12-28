import 'package:flutter/material.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/bean/settings/settings_list.dart';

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
    return SettingsListPage(
      title: '视频渲染器',
      sections: [
        SettingsRadioSection<String>(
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
          tiles: androidVideoRenderersList.entries
              .map((e) => SettingsTile<String>.radioTile(
                    title: Text(e.key),
                    description: Text(e.value),
                    radioValue: e.key,
                  ))
              .toList(),
        ),
      ],
    );
  }
}
