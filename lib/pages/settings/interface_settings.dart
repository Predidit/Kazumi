import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_dropdown_tile.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/modules/collect/collect_layout.dart';
import 'package:kazumi/services/platform/desktop_window_bounds_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';

class InterfaceSettingsPage extends StatefulWidget {
  const InterfaceSettingsPage({super.key});

  @override
  State<InterfaceSettingsPage> createState() => _InterfaceSettingsPageState();
}

class _InterfaceSettingsPageState extends State<InterfaceSettingsPage> {
  late bool showRating;
  late String defaultPage;
  late CollectLayout _defaultCollectLayout;
  bool _savingCollectLayout = false;
  bool _resettingWindow = false;
  static const _exitBehaviorTitles = ['退出 Kazumi', '最小化至托盘', '每次都询问'];
  int _exitBehavior = GStorage.getSetting(SettingsKeys.exitBehavior)
      .clamp(0, _exitBehaviorTitles.length - 1);

  static const Map<String, String> defaultPageMap = {
    '/tab/popular/': '推荐',
    '/tab/timeline/': '时间表',
    '/tab/collect/': '追番',
    '/tab/my/': '我的',
  };

  @override
  void initState() {
    super.initState();
    showRating = GStorage.getSetting(SettingsKeys.showRating);
    defaultPage = GStorage.getSetting(SettingsKeys.defaultStartupPage);
    _defaultCollectLayout = CollectLayout.fromValue(
      GStorage.getSetting(SettingsKeys.defaultCollectLayout),
    );
  }

  void updateDefaultPage(String page) {
    GStorage.putSetting(SettingsKeys.defaultStartupPage, page);
    setState(() {
      defaultPage = page;
    });
  }

  Future<void> _updateDefaultCollectLayout(CollectLayout layout) async {
    if (_savingCollectLayout || layout == _defaultCollectLayout) return;
    setState(() => _savingCollectLayout = true);
    try {
      await GStorage.putSetting(SettingsKeys.defaultCollectLayout, layout.name);
      if (mounted) setState(() => _defaultCollectLayout = layout);
    } catch (_) {
      if (mounted) KazumiDialog.showToast(message: '追番默认布局保存失败，请重试');
    } finally {
      if (mounted) setState(() => _savingCollectLayout = false);
    }
  }

  Future<void> _resetWindowBounds() async {
    if (_resettingWindow) return;
    setState(() => _resettingWindow = true);
    try {
      await DesktopWindowBoundsService.instance.resetToDefault();
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '窗口位置与大小已重置');
      }
    } catch (_) {
      if (mounted) {
        KazumiDialog.showToast(context: context, message: '窗口重置失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _resettingWindow = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsListPage(title: '界面', sections: [
      SettingsSection(tiles: [
        SettingsDropdownTile<String>(
          title: const Text('启动页面'),
          value: defaultPage,
          options: defaultPageMap,
          fallbackLabel: '推荐',
          onChanged: updateDefaultPage,
        ),
        SettingsDropdownTile<CollectLayout>(
          title: const Text('追番默认布局'),
          description: const Text('页面内切换不影响此设置'),
          enabled: !_savingCollectLayout,
          value: _defaultCollectLayout,
          options: {
            for (final layout in CollectLayout.values) layout: layout.label,
          },
          onChanged: _updateDefaultCollectLayout,
        ),
        SettingsTile.switchTile(
          onToggle: (value) async {
            showRating = value ?? !showRating;
            await GStorage.putSetting(SettingsKeys.showRating, showRating);
            setState(() {});
          },
          title: const Text('显示评分'),
          description: const Text('概览与番剧列表'),
          initialValue: showRating,
        ),
        if (isDesktop())
          SettingsDropdownTile<int>(
            title: const Text('关闭窗口时'),
            value: _exitBehavior,
            options: {
              for (var i = 0; i < _exitBehaviorTitles.length; i++)
                i: _exitBehaviorTitles[i],
            },
            onChanged: (value) {
              setState(() => _exitBehavior = value);
              GStorage.putSetting(SettingsKeys.exitBehavior, value);
            },
          ),
        if (isDesktop())
          SettingsTile(
            title: const Text('重置窗口位置与大小'),
            description: const Text('恢复默认尺寸并居中显示'),
            enabled: !_resettingWindow,
            onPressed: (_) => _resetWindowBounds(),
          ),
      ]),
    ]);
  }
}
