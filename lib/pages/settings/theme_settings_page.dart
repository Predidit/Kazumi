import 'dart:io';
import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/settings_option_dialog.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/bean/settings/theme_provider.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';

class ThemeSettingsPage extends StatefulWidget {
  const ThemeSettingsPage({super.key});

  @override
  State<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<ThemeSettingsPage> {
  static const Map<String, String> _themeModeOptions = {
    'system': '跟随系统',
    'light': '浅色',
    'dark': '深色',
  };

  Future<void> _update<T>(SettingKey<T> key, T value) async {
    final provider = context.read<ThemeProvider>();
    await GStorage.putSetting(key, value);
    provider.refresh();
  }

  String _schemeLabel(ThemeProvider provider) {
    if (provider.useDynamicColor) return systemSchemeLabel;
    final seed = provider.seedColor.toARGB32();
    for (final option in themeSeeds) {
      if (option.color.toARGB32() == seed) return option.label;
    }
    return '自定义';
  }

  String get _refreshRateLabel {
    final mode = GStorage.getSetting(SettingsKeys.displayMode) ?? '';
    final rate = RegExp(r'@ (\d+)').firstMatch(mode)?.group(1);
    return rate == null || rate == '0' ? '自动' : '$rate Hz';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ThemeProvider>();
    final themeMode = GStorage.getSetting(SettingsKeys.themeMode);
    final oledEnhance = GStorage.getSetting(SettingsKeys.oledEnhance);
    final useSystemFont = GStorage.getSetting(SettingsKeys.useSystemFont);
    final showWindowButton = GStorage.getSetting(SettingsKeys.showWindowButton);
    return SettingsDetailScaffold(
      title: const Text('外观'),
      actions: settingsDetailActions(context),
      body: SettingsList(
        maxWidth: 1000,
        sections: [
          SettingsSection(
            tiles: [
              settingsOptionTile<String>(
                title: '深色模式',
                value: themeMode,
                options: _themeModeOptions,
                fallbackLabel: '跟随系统',
                onChanged: (value) => _update(SettingsKeys.themeMode, value),
              ),
              SettingsTile.switchTile(
                onToggle: (value) =>
                    _update(SettingsKeys.oledEnhance, value ?? !oledEnhance),
                title: const Text('OLED 优化'),
                description: const Text('深色模式下使用纯黑背景'),
                initialValue: oledEnhance,
              ),
              SettingsTile.navigation(
                onPressed: (_) => context.pushNamed('/settings/theme/color'),
                title: const Text('配色方案'),
                value: Text(_schemeLabel(provider)),
              ),
            ],
          ),
          SettingsSection(
            title: const Text('显示'),
            tiles: [
              SettingsTile.switchTile(
                onToggle: (value) => _update(
                    SettingsKeys.useSystemFont, value ?? !useSystemFont),
                title: const Text('使用系统字体'),
                description: const Text('关闭后使用 MI Sans'),
                initialValue: useSystemFont,
              ),
              if (Platform.isAndroid)
                SettingsTile.navigation(
                  onPressed: (_) async {
                    await context.pushNamed('/settings/theme/display');
                    if (mounted) setState(() {});
                  },
                  title: const Text('屏幕帧率'),
                  value: Text(_refreshRateLabel),
                ),
              if (isDesktop())
                SettingsTile.switchTile(
                  onToggle: (value) async {
                    await GStorage.putSetting(SettingsKeys.showWindowButton,
                        value ?? !showWindowButton);
                    if (mounted) setState(() {});
                  },
                  title: const Text('使用系统标题栏'),
                  description: const Text('重启应用生效'),
                  initialValue: showWindowButton,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
