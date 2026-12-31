import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/network_mirror_settings.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/services/network/proxy_manager.dart';
import 'package:kazumi/services/storage/storage.dart';

class ProxySettingsPage extends StatefulWidget {
  const ProxySettingsPage({super.key});

  @override
  State<ProxySettingsPage> createState() => _ProxySettingsPageState();
}

class _ProxySettingsPageState extends State<ProxySettingsPage> {
  Future<void> _setProxyEnabled(bool value) async {
    if (value && !GStorage.getSetting(SettingsKeys.proxyConfigured)) {
      KazumiDialog.showToast(message: '请先在代理配置中完成测试');
      return;
    }
    await GStorage.putSetting(SettingsKeys.proxyEnable, value);
    if (value) {
      ProxyManager.applyProxy();
    } else {
      ProxyManager.clearProxy();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final proxyEnabled = GStorage.getSetting(SettingsKeys.proxyEnable);
    return SettingsListPage(
      title: '网络',
      sections: [
        const NetworkMirrorSettings(),
        SettingsSection(
          title: const Text('代理'),
          tiles: [
            SettingsTile.switchTile(
              onToggle: (value) => _setProxyEnabled(value ?? !proxyEnabled),
              title: const Text('启用代理'),
              initialValue: proxyEnabled,
            ),
            SettingsTile(
              onPressed: (_) async {
                await context.pushNamed('/settings/proxy/editor');
                if (mounted) setState(() {});
              },
              title: const Text('代理配置'),
              value: Text(
                GStorage.getSetting(SettingsKeys.proxyConfigured)
                    ? '已配置'
                    : '未配置',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );
  }
}
