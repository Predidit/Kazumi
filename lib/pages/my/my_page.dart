import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/pages/menu/route_visibility.dart';
import 'package:kazumi/pages/my/my_compact_view.dart';
import 'package:kazumi/pages/my/my_controller.dart';
import 'package:kazumi/pages/my/my_space_view.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/utils/device.dart';

class MyPage extends StatefulWidget {
  const MyPage({
    super.key,
    required this.controller,
    required this.pluginsController,
  });

  final MyController controller;
  final PluginsController pluginsController;

  @override
  State<MyPage> createState() => _MyPageState();
}

class _MyPageState extends State<MyPage> {
  bool _attached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _setAttached(!RouteVisibility.isCoveredOf(context));
  }

  @override
  void didUpdateWidget(covariant MyPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_attached && oldWidget.controller != widget.controller) {
      oldWidget.controller.detach();
      widget.controller.attach();
    }
  }

  @override
  void dispose() {
    _setAttached(false);
    super.dispose();
  }

  void _setAttached(bool value) {
    if (_attached == value) return;
    _attached = value;
    if (value) {
      widget.controller.attach();
    } else {
      widget.controller.detach();
    }
  }

  void _open(MyDestination destination) =>
      context.pushNamed(switch (destination) {
        MyDestination.theme => '/settings/theme',
        MyDestination.player => '/settings/player',
        MyDestination.danmaku => '/settings/danmaku/',
        MyDestination.rules => '/settings/plugin/',
        MyDestination.history => '/settings/history/',
        MyDestination.downloads => '/settings/download/',
        MyDestination.sync => '/settings/sync',
        MyDestination.storage => '/settings/storage',
        MyDestination.about => '/settings/about/',
      });

  @override
  Widget build(BuildContext context) {
    // Follows the navigation shell, so both switch in the same frame.
    final wide = MediaQuery.orientationOf(context) == Orientation.landscape;
    return Scaffold(
      appBar: SysAppBar(
        toolbarHeight: wide ? 72 : 64,
        title: wide
            ? Padding(
                padding: const EdgeInsets.only(
                    left: MySpaceView.inset - NavigationToolbar.kMiddleSpacing),
                child: Text(
                  '我的',
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              )
            // Full width keeps it start-aligned on iOS, above the total.
            : const SizedBox(
                width: double.infinity,
                child: Text('近 7 天观看'),
              ),
        needTopOffset: false,
        actions: [
          Padding(
            padding: EdgeInsets.only(
                right: isDesktop()
                    ? 8
                    : wide
                        ? MySpaceView.inset
                        : NavigationToolbar.kMiddleSpacing),
            child: MySettingsButton(
              onTap: () => context.pushNamed('/settings/'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Observer(builder: (context) {
          final stats = widget.controller.watchStats;
          return wide
              ? MySpaceView(stats: stats, onOpen: _open)
              : MyCompactView(
                  stats: stats,
                  ruleCount: widget.pluginsController.pluginList.length,
                  onOpen: _open,
                );
        }),
      ),
    );
  }
}
