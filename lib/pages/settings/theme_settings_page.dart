import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/palette_card.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/theme_provider.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/bean/settings/settings_dropdown_tile.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:window_manager/window_manager.dart';
import 'package:kazumi/utils/device.dart';
import 'package:kazumi/utils/theme.dart';

class ThemeSettingsPage extends StatefulWidget {
  const ThemeSettingsPage({super.key});

  @override
  State<ThemeSettingsPage> createState() => _ThemeSettingsPageState();
}

class _ThemeSettingsPageState extends State<ThemeSettingsPage> {
  late dynamic defaultThemeMode;
  late dynamic defaultThemeColor;
  late bool oledEnhance;
  late bool useDynamicColor;
  late bool showWindowButton;
  late bool useSystemFont;
  late final ThemeProvider themeProvider;

  @override
  void initState() {
    super.initState();
    defaultThemeMode = GStorage.getSetting(SettingsKeys.themeMode);
    defaultThemeColor = GStorage.getSetting(SettingsKeys.themeColor);
    oledEnhance = GStorage.getSetting(SettingsKeys.oledEnhance);
    useDynamicColor = GStorage.getSetting(SettingsKeys.useDynamicColor);
    showWindowButton = GStorage.getSetting(SettingsKeys.showWindowButton);
    useSystemFont = GStorage.getSetting(SettingsKeys.useSystemFont);
    themeProvider = context.read<ThemeProvider>();
  }

  void setTheme(Color? color) {
    var defaultDarkTheme = ThemeData(
        useMaterial3: true,
        fontFamily: themeProvider.currentFontFamily,
        brightness: Brightness.dark,
        colorSchemeSeed: color,
        progressIndicatorTheme: progressIndicatorTheme2024,
        sliderTheme: sliderTheme2024,
        pageTransitionsTheme: pageTransitionsTheme2024);
    var oledTheme = oledDarkTheme(defaultDarkTheme);
    themeProvider.setTheme(
      ThemeData(
          useMaterial3: true,
          fontFamily: themeProvider.currentFontFamily,
          brightness: Brightness.light,
          colorSchemeSeed: color,
          progressIndicatorTheme: progressIndicatorTheme2024,
          sliderTheme: sliderTheme2024,
          pageTransitionsTheme: pageTransitionsTheme2024),
      oledEnhance ? oledTheme : defaultDarkTheme,
    );
    defaultThemeColor = color?.toARGB32().toRadixString(16) ?? 'default';
    GStorage.putSetting(SettingsKeys.themeColor, defaultThemeColor);
  }

  void resetTheme() {
    var defaultDarkTheme = ThemeData(
        useMaterial3: true,
        fontFamily: themeProvider.currentFontFamily,
        brightness: Brightness.dark,
        colorSchemeSeed: Colors.green,
        progressIndicatorTheme: progressIndicatorTheme2024,
        sliderTheme: sliderTheme2024,
        pageTransitionsTheme: pageTransitionsTheme2024);
    var oledTheme = oledDarkTheme(defaultDarkTheme);
    themeProvider.setTheme(
      ThemeData(
          useMaterial3: true,
          fontFamily: themeProvider.currentFontFamily,
          brightness: Brightness.light,
          colorSchemeSeed: Colors.green,
          progressIndicatorTheme: progressIndicatorTheme2024,
          sliderTheme: sliderTheme2024,
          pageTransitionsTheme: pageTransitionsTheme2024),
      oledEnhance ? oledTheme : defaultDarkTheme,
    );
    defaultThemeColor = 'default';
    GStorage.putSetting(SettingsKeys.themeColor, 'default');
  }

  void updateTheme(String theme) async {
    if (theme == 'dark') {
      themeProvider.setThemeMode(ThemeMode.dark);
    }
    if (theme == 'light') {
      themeProvider.setThemeMode(ThemeMode.light);
    }
    if (theme == 'system') {
      themeProvider.setThemeMode(ThemeMode.system);
    }
    await GStorage.putSetting(SettingsKeys.themeMode, theme);
    setState(() {
      defaultThemeMode = theme;
    });

    // Update Windows title bar theme
    if (Platform.isWindows) {
      await windowManager.setBrightness(
          themeProvider.isEffectiveDark() ? Brightness.dark : Brightness.light);
    }
  }

  void updateOledEnhance() {
    dynamic color;
    oledEnhance = GStorage.getSetting(SettingsKeys.oledEnhance);
    if (defaultThemeColor == 'default') {
      color = Colors.green;
    } else {
      color = Color(int.parse(defaultThemeColor, radix: 16));
    }
    setTheme(color);
  }

  String get _themeColorLabel => colorThemeTypes.firstWhere(
        (e) =>
            (e['color'] as Color).toARGB32().toRadixString(16) ==
            defaultThemeColor,
        orElse: () => colorThemeTypes.first,
      )['label'];

  String get _refreshRateLabel {
    final mode = GStorage.getSetting(SettingsKeys.displayMode) ?? '';
    final rate = RegExp(r'@ (\d+)').firstMatch(mode)?.group(1);
    return rate == null || rate == '0' ? '自动' : '$rate Hz';
  }

  @override
  Widget build(BuildContext context) {
    return SettingsListPage(title: '外观', sections: [
      SettingsSection(
        tiles: [
          SettingsDropdownTile<String>(
            title: const Text('深色模式'),
            value: defaultThemeMode,
            fallbackLabel: '跟随系统',
            options: const {'system': '跟随系统', 'light': '浅色', 'dark': '深色'},
            onChanged: updateTheme,
          ),
          SettingsTile.switchTile(
            onToggle: (value) async {
              oledEnhance = value ?? !oledEnhance;
              await GStorage.putSetting(SettingsKeys.oledEnhance, oledEnhance);
              updateOledEnhance();
              setState(() {});
            },
            title: const Text('OLED 优化'),
            description: const Text('深色模式下使用纯黑背景'),
            initialValue: oledEnhance,
          ),
          SettingsTile.switchTile(
            enabled: !Platform.isIOS,
            onToggle: (value) async {
              useDynamicColor = value ?? !useDynamicColor;
              await GStorage.putSetting(
                  SettingsKeys.useDynamicColor, useDynamicColor);
              themeProvider.setDynamic(useDynamicColor);
              setState(() {});
            },
            title: const Text('动态配色'),
            description: const Text('需要 Android 12 或桌面平台'),
            initialValue: useDynamicColor,
          ),
          SettingsTile(
            enabled: !useDynamicColor,
            onPressed: (_) async {
              await KazumiDialog.show(builder: (context) {
                return AlertDialog(
                  title: Text('配色方案'),
                  content: StatefulBuilder(
                      builder: (BuildContext context, StateSetter setState) {
                    final List<Map<String, dynamic>> colorThemes =
                        colorThemeTypes;
                    return Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: isDesktop() ? 8 : 0,
                      children: [
                        ...colorThemes.map(
                          (e) {
                            final index = colorThemes.indexOf(e);
                            return GestureDetector(
                              onTap: () {
                                index == 0
                                    ? resetTheme()
                                    : setTheme(e['color']);
                                KazumiDialog.dismiss();
                              },
                              child: Column(
                                children: [
                                  PaletteCard(
                                    color: e['color'],
                                    selected:
                                        (e['color'].value.toRadixString(16) ==
                                                defaultThemeColor ||
                                            (defaultThemeColor == 'default' &&
                                                index == 0)),
                                  ),
                                  Text(e['label']),
                                ],
                              ),
                            );
                          },
                        )
                      ],
                    );
                  }),
                );
              });
              if (mounted) setState(() {});
            },
            title: const Text('配色方案'),
            value: Text(_themeColorLabel),
            trailing: const Icon(Icons.arrow_drop_down_rounded),
          ),
        ],
      ),
      SettingsSection(
        title: const Text('显示'),
        tiles: [
          SettingsTile.switchTile(
            onToggle: (value) async {
              useSystemFont = value ?? !useSystemFont;
              await GStorage.putSetting(
                  SettingsKeys.useSystemFont, useSystemFont);
              themeProvider.setFontFamily(useSystemFont);
              dynamic color;
              if (defaultThemeColor == 'default') {
                color = Colors.green;
              } else {
                color = Color(int.parse(defaultThemeColor, radix: 16));
              }
              setTheme(color);
              setState(() {});
            },
            title: const Text('使用系统字体'),
            description: const Text('关闭后使用 MI Sans'),
            initialValue: useSystemFont,
          ),
          if (Platform.isAndroid)
            SettingsTile(
              onPressed: (_) async {
                await context.pushNamed('/settings/theme/display');
                if (mounted) setState(() {});
              },
              title: const Text('屏幕帧率'),
              value: Text(_refreshRateLabel),
              trailing: const Icon(Icons.chevron_right_rounded),
            ),
          if (isDesktop())
            SettingsTile.switchTile(
              onToggle: (value) async {
                showWindowButton = value ?? !showWindowButton;
                await GStorage.putSetting(
                    SettingsKeys.showWindowButton, showWindowButton);
                setState(() {});
              },
              title: const Text('使用系统标题栏'),
              description: const Text('重启应用生效'),
              initialValue: showWindowButton,
            ),
        ],
      ),
    ]);
  }
}
