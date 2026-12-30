import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/pages/settings/sync/sync_settings_controller.dart';
import 'package:kazumi/pages/settings/sync/sync_settings_widgets.dart';
import 'package:kazumi/services/sync/bangumi_sync_service.dart';

class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key, required this.controller});

  final SyncSettingsController controller;

  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  final _bangumi = BangumiSyncService();

  SyncSettingsController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.attach();
  }

  @override
  void dispose() {
    _controller.detach();
    super.dispose();
  }

  Future<void> _open(String route) async {
    await context.pushNamed(route);
    _controller.clearResult();
  }

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          final connected =
              _controller.hasToken || _controller.webDavUrl.isNotEmpty;
          return SettingsDetailScaffold(
            title: const Text('同步'),
            subtitle: Text(_controller.status),
            actions: settingsDetailActions(context),
            body: SettingsList(
              maxWidth: 1000,
              sections: [
                if (connected) ...[
                  SettingsSection(
                    tiles: [
                      if (_controller.hasToken) _buildItem(SyncItem.bangumi),
                      if (_controller.webDavUrl.isNotEmpty)
                        ...SyncItem.webDav.map(_buildItem),
                    ],
                  ),
                  CustomSettingsSection(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: 16,
                        end: 16,
                        bottom: 16,
                      ),
                      child: SyncButton(
                        progress: _controller.progress,
                        onPressed:
                            _controller.canSync ? _controller.sync : null,
                      ),
                    ),
                  ),
                ],
                _buildServicesSection(
                  title: connected ? const Text('服务') : null,
                ),
              ],
            ),
          );
        },
      );

  AbstractSettingsTile _buildItem(SyncItem item) {
    final enabled = _controller.isEnabled(item);
    final error = _controller.errorOf(item);
    return SettingsTile.switchTile(
      title: Text(item.label),
      description: error != null
          ? _errorText(error)
          : Text(_controller.descriptionOf(item)),
      initialValue: enabled,
      enabled: !_controller.isLocked(item),
      onToggle: (value) => _controller.toggle(item, value ?? !enabled),
    );
  }

  SettingsSection _buildServicesSection({Widget? title}) {
    final hasToken = _controller.hasToken;
    final webDavUrl = _controller.webDavUrl;
    final host = Uri.tryParse(webDavUrl)?.host ?? '';
    return SettingsSection(
      title: title,
      tiles: [
        _buildService(
          title: 'Bangumi',
          route: '/settings/sync/bangumi',
          connected: hasToken,
          error: hasToken ? _bangumi.lastError : null,
          description: !hasToken
              ? '同步追番状态'
              : _bangumi.isConnecting
                  ? '正在连接…'
                  : _bangumi.initialized
                      ? _bangumi.username
                      : '尚未验证',
        ),
        _buildService(
          title: 'WebDAV',
          route: '/settings/sync/webdav',
          connected: webDavUrl.isNotEmpty,
          error: _controller.webDavError,
          description: webDavUrl.isEmpty
              ? '同步观看记录、弹幕屏蔽词与收藏'
              : _controller.connectingWebDav
                  ? '正在连接…'
                  : host.isEmpty
                      ? webDavUrl
                      : host,
        ),
      ],
    );
  }

  AbstractSettingsTile _buildService({
    required String title,
    required String route,
    required bool connected,
    required String description,
    String? error,
  }) =>
      SettingsTile.navigation(
        title: Text(title),
        description: error == null ? Text(description) : _errorText(error),
        trailing: connected
            ? null
            : StateActionButton.tonal(
                onPressed: () => _open(route), text: '连接'),
        onPressed: (_) => _open(route),
      );

  Widget _errorText(String message) => Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
}
