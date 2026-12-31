import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/settings_option_dialog.dart';
import 'package:kazumi/modules/danmaku/danmaku_ch_convert.dart';
import 'package:kazumi/services/storage/storage.dart';

extension _ConversionLabel on DanmakuChConvert {
  String get label => switch (this) {
        DanmakuChConvert.none => '不转换',
        DanmakuChConvert.simplified => '转为简体',
        DanmakuChConvert.traditional => '转为繁体',
      };
}

class DanmakuChConvertTile extends AbstractSettingsTile {
  const DanmakuChConvertTile({super.key});

  @override
  Widget build(BuildContext context) => const _DanmakuChConvertTileContent();
}

class _DanmakuChConvertTileContent extends StatefulWidget {
  const _DanmakuChConvertTileContent();

  @override
  State<_DanmakuChConvertTileContent> createState() =>
      _DanmakuChConvertTileContentState();
}

class _DanmakuChConvertTileContentState
    extends State<_DanmakuChConvertTileContent> {
  late final _settingsChanges = GStorage.watchSettings([
    SettingsKeys.danmakuChConvert,
  ]);
  bool _saving = false;

  Future<void> _selectMode(DanmakuChConvert mode) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await GStorage.putSetting(SettingsKeys.danmakuChConvert, mode.value);
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '简繁转换设置保存失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: _settingsChanges,
      builder: (context, _) {
        final mode = DanmakuChConvert.fromValue(
          GStorage.getSetting(SettingsKeys.danmakuChConvert),
        );
        return SettingsOptionTile<DanmakuChConvert>(
          title: '简繁转换',
          description: '对已缓存的弹幕无效',
          enabled: !_saving,
          value: mode,
          options: {
            for (final option in DanmakuChConvert.values) option: option.label,
          },
          onChanged: _selectMode,
        );
      },
    );
  }
}
