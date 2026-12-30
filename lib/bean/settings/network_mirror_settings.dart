import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/settings_option_dialog.dart';
import 'package:kazumi/services/network/acceleration_mode.dart';
import 'package:kazumi/services/network/bangumi_acceleration.dart';
import 'package:kazumi/services/network/image_acceleration.dart';
import 'package:kazumi/services/network/rules_mirror.dart';
import 'package:kazumi/services/storage/storage.dart';

class NetworkMirrorSettings extends AbstractSettingsSection {
  const NetworkMirrorSettings({super.key, this.margin});

  final EdgeInsetsDirectional? margin;

  @override
  Widget build(BuildContext context) =>
      _NetworkMirrorSettingsContent(margin: margin);
}

class _NetworkMirrorSettingsContent extends StatefulWidget {
  const _NetworkMirrorSettingsContent({this.margin});

  final EdgeInsetsDirectional? margin;

  @override
  State<_NetworkMirrorSettingsContent> createState() =>
      _NetworkMirrorSettingsContentState();
}

class _NetworkMirrorSettingsContentState
    extends State<_NetworkMirrorSettingsContent> {
  @override
  Widget build(BuildContext context) => SettingsSection(
        margin: widget.margin,
        tiles: [
          _tile(
            title: '番剧条目加速',
            description: '番剧信息与评论',
            current: BangumiAcceleration.current,
            modes: BangumiAcceleration.values,
            setting: SettingsKeys.bangumiAcceleration,
          ),
          _tile(
            title: '规则仓库加速',
            description: '规则下载与更新',
            current: RulesMirror.current,
            modes: RulesMirror.values,
            setting: SettingsKeys.rulesMirror,
          ),
          _tile(
            title: '图片加速',
            description: '封面与头像',
            current: ImageAcceleration.current,
            modes: ImageAcceleration.values,
            setting: SettingsKeys.imageAcceleration,
          ),
        ],
      );

  SettingsTile _tile<T extends AccelerationMode>({
    required String title,
    required String description,
    required T current,
    required List<T> modes,
    required SettingKey<String> setting,
  }) =>
      SettingsTile.navigation(
        title: Text(title),
        description: Text(
          description,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        value: Text(current.label),
        onPressed: (context) async {
          final changed = await selectAccelerationMode(
            context,
            title: title,
            current: current,
            modes: modes,
            setting: setting,
          );
          if (changed && mounted) setState(() {});
        },
      );
}

/// Shows a picker for [modes] and saves the choice; returns whether it changed.
Future<bool> selectAccelerationMode<T extends AccelerationMode>(
  BuildContext context, {
  required String title,
  required T current,
  required List<T> modes,
  required SettingKey<String> setting,
}) async {
  final selected = await showSettingsOptionDialog<T>(
    context,
    title: title,
    groupValue: current,
    options: [
      for (final mode in modes)
        SettingsOption<T>(
          value: mode,
          title: mode.label,
          description: mode.description,
        ),
    ],
  );
  if (selected == null || selected == current) return false;
  await GStorage.putSetting(setting, selected.name);
  return true;
}
