import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';

class DecoderSettings extends StatefulWidget {
  const DecoderSettings({super.key});

  @override
  State<DecoderSettings> createState() => _DecoderSettingsState();
}

class _DecoderSettingsState extends State<DecoderSettings> {
  late String _decoder = GStorage.getSetting(SettingsKeys.hardwareDecoder);

  @override
  Widget build(BuildContext context) {
    return SettingsDetailScaffold(
      title: const Text('硬件解码器'),
      subtitle: const Text('不支持的解码器会改用软件解码'),
      actions: settingsDetailActions(context),
      body: SettingsList(
        maxWidth: 1000,
        sections: [
          SettingsSection(
            tiles: hardwareDecodersList.entries
                .map((e) => SettingsTile<String>.radioTile(
                      title: Text(e.key),
                      description: Text(e.value),
                      radioValue: e.key,
                      groupValue: _decoder,
                      onChanged: (String? value) {
                        if (value != null) {
                          GStorage.putSetting<String>(
                              SettingsKeys.hardwareDecoder, value);
                          setState(() {
                            _decoder = value;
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
