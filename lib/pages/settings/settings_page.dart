import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/pages/settings/player_settings.dart';
import 'package:kazumi/utils/constants.dart';

const List<SettingsCategoryGroup<String>> _settingsGroups = [
  SettingsCategoryGroup(
    categories: [
      SettingsCategory(
        id: '/settings/player',
        title: '播放',
        description: '解码、渲染与播放行为',
        icon: Icons.display_settings_rounded,
      ),
      SettingsCategory(
        id: '/settings/danmaku',
        title: '弹幕',
        description: '来源与显示效果',
        icon: Icons.subtitles_rounded,
      ),
      SettingsCategory(
        id: '/settings/keyboard',
        title: '操作',
        description: '播放器按键映射',
        icon: Icons.keyboard_rounded,
      ),
    ],
  ),
  SettingsCategoryGroup(
    title: '资源',
    categories: [
      SettingsCategory(
        id: '/settings/plugin',
        title: '规则',
        description: '番剧资源规则',
        icon: Icons.extension_rounded,
      ),
      SettingsCategory(
        id: '/settings/download-settings',
        title: '下载',
        description: '并发数与保存位置',
        icon: Icons.downloading_rounded,
      ),
    ],
  ),
  SettingsCategoryGroup(
    title: '应用',
    categories: [
      SettingsCategory(
        id: '/settings/theme',
        title: '外观',
        description: '主题、配色与字体',
        icon: Icons.palette_rounded,
      ),
      SettingsCategory(
        id: '/settings/interface',
        title: '界面',
        description: '启动页面与展示信息',
        icon: Icons.pages_rounded,
      ),
      SettingsCategory(
        id: '/settings/sync',
        title: '同步',
        description: '追番状态与多设备同步',
        icon: Icons.cloud_rounded,
      ),
      SettingsCategory(
        id: '/settings/proxy',
        title: '网络',
        description: '访问加速与代理',
        icon: Icons.language_rounded,
      ),
    ],
  ),
  SettingsCategoryGroup(
    title: '其他',
    categories: [
      SettingsCategory(
        id: '/settings/update',
        title: '更新',
        description: '应用与规则更新',
        icon: Icons.update_rounded,
      ),
      SettingsCategory(
        id: '/settings/storage',
        title: '存储与日志',
        description: '图片缓存与错误日志',
        icon: Icons.storage_rounded,
      ),
      SettingsCategory(
        id: '/settings/about',
        title: '关于',
        description: '版本与开源信息',
        icon: Icons.info_outline_rounded,
      ),
    ],
  ),
];

String _normalizePath(String path) =>
    path.endsWith('/') ? path.substring(0, path.length - 1) : path;

bool _isWithinPath(String location, String path) =>
    location == path || location.startsWith('$path/');

String _categoryPath(String location) {
  if (location == '/settings') {
    return '/settings/player';
  }
  for (final group in _settingsGroups) {
    for (final category in group.categories) {
      if (_isWithinPath(location, category.id)) {
        return category.id;
      }
    }
  }
  return location;
}

class _SettingsCategorySelected extends Notification {
  const _SettingsCategorySelected(this.path);

  final String path;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.location});

  final String location;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _outletKey = GlobalKey<RouterOutletState>();
  Object? _categoryNavigation;
  late String _location = _normalizePath(widget.location);

  String get _selectedCategoryPath => _categoryPath(_location);
  bool get _isSecondaryRoute =>
      _location != '/settings' && _location != _selectedCategoryPath;

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _categoryNavigation = null;
      _location = _normalizePath(widget.location);
    }
  }

  void _replaceCategory(String path) {
    final outlet = _outletKey.currentState!;
    // Nested pushes leave _location unchanged, so check the stack as well.
    if (!outlet.canPop &&
        !_isSecondaryRoute &&
        _selectedCategoryPath == path) {
      return;
    }
    _categoryNavigation = null;
    outlet.navigate(path);
    setState(() => _location = path);
  }

  Future<void> _pushCategory(String path) async {
    if (_categoryNavigation != null) return;
    final navigation = Object();
    final previousLocation = _location;
    _categoryNavigation = navigation;
    setState(() => _location = path);
    await _outletKey.currentState!.push<void>(path);
    // Ignore completions from history replaced by a rail selection.
    if (!mounted || _categoryNavigation != navigation) return;
    setState(() {
      _categoryNavigation = null;
      _location = previousLocation;
    });
  }

  /// Honors PopScope, unlike [RouterOutletState.maybePop].
  NavigatorState? get _outletNavigator {
    NavigatorState? navigator;
    void visit(Element element) {
      if (element case StatefulElement(state: final NavigatorState state)) {
        navigator = state;
      } else {
        element.visitChildElements(visit);
      }
    }

    _outletKey.currentContext?.visitChildElements(visit);
    return navigator;
  }

  Future<void> _goBack() async {
    if (await _outletNavigator?.maybePop() ?? false) return;
    if (mounted) _exitSettings();
  }

  void _exitSettings() {
    if (!context.maybePop()) context.navigate('/tab/my');
  }

  @override
  Widget build(BuildContext context) {
    return NavigatorPopHandler<Object?>(
      onPopWithResult: (_) => _goBack(),
      child: SettingsAdaptiveLayout<String>(
        appBar: SysAppBar(
          title: const Text('设置'),
          leading: IconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _exitSettings,
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        groups: _settingsGroups,
        selectedId: _selectedCategoryPath,
        showDetailBackButton: _isSecondaryRoute ? true : null,
        onDetailBack: _goBack,
        onCategorySelected: _replaceCategory,
        child: NotificationListener<_SettingsCategorySelected>(
          onNotification: (notification) {
            _pushCategory(notification.path);
            return true;
          },
          child: Theme(
            data: Theme.of(context).copyWith(
              pageTransitionsTheme: settingsPageTransitionsTheme,
            ),
            child: RouterOutlet(key: _outletKey),
          ),
        ),
      ),
    );
  }
}

class SettingsIndexPage extends StatelessWidget {
  const SettingsIndexPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = SettingsPaneScope.maybeOf(context);
    if (scope?.embedded ?? false) {
      return const PlayerSettingsPage();
    }
    return Scaffold(
      appBar: SysAppBar(
        title: const Text('设置'),
        leading: scope == null
            ? null
            : IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: scope.onBack,
                icon: const Icon(Icons.arrow_back),
              ),
      ),
      body: SettingsCategoryList<String>(
        maxWidth: 1000,
        groups: _settingsGroups,
        onCategorySelected: (path) =>
            _SettingsCategorySelected(path).dispatch(context),
      ),
    );
  }
}
