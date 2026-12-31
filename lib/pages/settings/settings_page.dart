import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/pages/settings/player_settings.dart';
import 'package:kazumi/utils/constants.dart';

class _SettingsCategory {
  const _SettingsCategory({
    required this.label,
    required this.description,
    required this.icon,
    required this.path,
  });

  final String label;
  final String description;
  final IconData icon;
  final String path;
}

class _SettingsGroup {
  const _SettingsGroup({this.title, required this.categories});

  final String? title;
  final List<_SettingsCategory> categories;
}

const List<_SettingsGroup> _settingsGroups = [
  _SettingsGroup(
    categories: [
      _SettingsCategory(
        label: '播放',
        description: '解码、渲染与播放行为',
        icon: Icons.display_settings_rounded,
        path: '/settings/player',
      ),
      _SettingsCategory(
        label: '弹幕',
        description: '来源与显示效果',
        icon: Icons.subtitles_rounded,
        path: '/settings/danmaku',
      ),
      _SettingsCategory(
        label: '操作',
        description: '播放器按键映射',
        icon: Icons.keyboard_rounded,
        path: '/settings/keyboard',
      ),
    ],
  ),
  _SettingsGroup(
    title: '资源',
    categories: [
      _SettingsCategory(
        label: '规则',
        description: '番剧资源规则',
        icon: Icons.extension_rounded,
        path: '/settings/plugin',
      ),
      _SettingsCategory(
        label: '下载',
        description: '并发数与保存位置',
        icon: Icons.downloading_rounded,
        path: '/settings/download-settings',
      ),
    ],
  ),
  _SettingsGroup(
    title: '应用',
    categories: [
      _SettingsCategory(
        label: '外观',
        description: '主题、配色与字体',
        icon: Icons.palette_rounded,
        path: '/settings/theme',
      ),
      _SettingsCategory(
        label: '界面',
        description: '启动页面与展示信息',
        icon: Icons.pages_rounded,
        path: '/settings/interface',
      ),
      _SettingsCategory(
        label: '同步',
        description: '追番状态与多设备同步',
        icon: Icons.cloud_rounded,
        path: '/settings/sync',
      ),
      _SettingsCategory(
        label: '网络',
        description: '访问加速与代理',
        icon: Icons.language_rounded,
        path: '/settings/proxy',
      ),
    ],
  ),
  _SettingsGroup(
    title: '其他',
    categories: [
      _SettingsCategory(
        label: '更新',
        description: '应用与规则更新',
        icon: Icons.update_rounded,
        path: '/settings/update',
      ),
      _SettingsCategory(
        label: '存储与日志',
        description: '图片缓存与错误日志',
        icon: Icons.storage_rounded,
        path: '/settings/storage',
      ),
      _SettingsCategory(
        label: '关于',
        description: '版本与开源信息',
        icon: Icons.info_outline_rounded,
        path: '/settings/about',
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
      if (_isWithinPath(location, category.path)) {
        return category.path;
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
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 250);
    final wideAppBar = SysAppBar(
      title: const Text('设置'),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: _exitSettings,
      ),
    );

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= LayoutBreakpoint.compact['width']!;
      return NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => _goBack(),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: wide ? 1.0 : 0.0),
          duration: duration,
          curve: Curves.easeInOutCubic,
          builder: (context, t, bodyChild) {
            final opacity = t.clamp(0.0, 1.0);
            return Scaffold(
              appBar: t > 0
                  ? _AnimatedAppBar(factor: t, child: wideAppBar)
                  : null,
              body: SafeArea(
                top: false,
                bottom: false,
                left: t > 0,
                right: t > 0,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Keep the outlet at the same tree position on resize.
                    Offstage(
                      offstage: t == 0,
                      child: ClipRect(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          widthFactor: t,
                          child: Opacity(
                            opacity: opacity,
                            child: SizedBox(
                              width: 280,
                              height: double.infinity,
                              child: _SettingsRail(
                                selectedPath: _selectedCategoryPath,
                                onSelect: _replaceCategory,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: bodyChild!),
                  ],
                ),
              ),
            );
          },
          child: SettingsPaneScope(
            embedded: wide,
            showBackButton: _isSecondaryRoute,
            onBack: _goBack,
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
        ),
      );
    });
  }
}

class _AnimatedAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _AnimatedAppBar({
    required this.child,
    required this.factor,
  });

  final PreferredSizeWidget child;
  final double factor;

  @override
  Size get preferredSize =>
      Size.fromHeight(child.preferredSize.height * factor);

  @override
  Widget build(BuildContext context) {
    final fullHeight =
        child.preferredSize.height + MediaQuery.paddingOf(context).top;
    return ClipRect(
      child: OverflowBox(
        alignment: Alignment.bottomCenter,
        minHeight: fullHeight,
        maxHeight: fullHeight,
        child: Opacity(
          opacity: factor.clamp(0.0, 1.0),
          child: child,
        ),
      ),
    );
  }
}

class SettingsIndexPage extends StatelessWidget {
  const SettingsIndexPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (SettingsPaneScope.of(context)?.embedded ?? false) {
      return const PlayerSettingsPage();
    }
    return SettingsListPage(
      title: '设置',
      sections: [
        for (final group in _settingsGroups)
          SettingsSection(
            title: group.title == null ? null : Text(group.title!),
            tiles: [
              for (final category in group.categories)
                SettingsCategoryTile(
                  icon: category.icon,
                  title: category.label,
                  description: category.description,
                  onTap: () =>
                      _SettingsCategorySelected(category.path).dispatch(context),
                ),
            ],
          ),
      ],
    );
  }
}

class _SettingsRail extends StatelessWidget {
  const _SettingsRail({required this.selectedPath, required this.onSelect});

  final String selectedPath;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final mediaPadding = MediaQuery.paddingOf(context);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView(
        padding: EdgeInsetsDirectional.fromSTEB(
          0,
          4 + mediaPadding.top,
          0,
          16 + mediaPadding.bottom,
        ),
        children: [
          for (final group in _settingsGroups) ...[
            if (group.title != null)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(28, 16, 20, 8),
                child: SectionHeader(title: Text(group.title!)),
              ),
            for (final category in group.categories)
              _RailDestination(
                category: category,
                selected: selectedPath == category.path,
                onTap: () => onSelect(category.path),
              ),
          ],
        ],
      ),
    );
  }
}

class _RailDestination extends StatelessWidget {
  const _RailDestination({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final _SettingsCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final foreground = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Material(
          color: selected ? colorScheme.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  Icon(category.icon, size: 24, color: foreground),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      category.label,
                      style: TextStyle(
                        color: foreground,
                        fontWeight: FontWeight.w500,
                        fontSize: 15,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
