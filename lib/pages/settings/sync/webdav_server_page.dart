import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/pages/settings/sync/sync_settings_widgets.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/sync/webdav.dart';

class WebDavServerPage extends StatefulWidget {
  const WebDavServerPage({super.key});

  @override
  State<WebDavServerPage> createState() => _WebDavServerPageState();
}

class _WebDavServerPageState extends State<WebDavServerPage> {
  final _formKey = GlobalKey<FormState>();
  final _url =
      TextEditingController(text: GStorage.getSetting(SettingsKeys.webDavURL));
  final _username = TextEditingController(
      text: GStorage.getSetting(SettingsKeys.webDavUsername));
  final _password = TextEditingController(
      text: GStorage.getSetting(SettingsKeys.webDavPassword));
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await GStorage.putSetting(SettingsKeys.webDavURL, _url.text.trim());
      await GStorage.putSetting(
          SettingsKeys.webDavUsername, _username.text.trim());
      await GStorage.putSetting(SettingsKeys.webDavPassword, _password.text);
      await WebDav().init();
    } catch (e) {
      KazumiLogger().w('WebDAV configuration failed', error: e);
      await WebDav().setEnabled(false);
      _error = '连接失败，同步已关闭。请检查服务器地址、账号和密码后重试';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (_error != null) return;
    KazumiDialog.showToast(message: '已连接 WebDAV');
    context.pop();
  }

  String? _validateUrl(String? value) {
    final uri = Uri.tryParse(value?.trim() ?? '');
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return '请输入完整的 http:// 或 https:// 地址';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: SettingsListPage(
          title: 'WebDAV',
          subtitle: '凭据仅保存在本机',
          sections: [
            Form(
              key: _formKey,
              onChanged: () {
                if (_error != null && !_saving) setState(() => _error = null);
              },
              child: SyncForm(
                error: _error,
                fields: [
                  SyncTextField(
                    controller: _url,
                    label: '地址',
                    hint: 'https://example.com/dav/',
                    enabled: !_saving,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.next,
                    validator: _validateUrl,
                  ),
                  SyncTextField(
                    controller: _username,
                    label: '用户名',
                    enabled: !_saving,
                    textInputAction: TextInputAction.next,
                  ),
                  SyncTextField(
                    controller: _password,
                    label: '密码或应用授权码',
                    secret: true,
                    enabled: !_saving,
                    onSubmitted: (_) => _save(),
                  ),
                ],
                actions: [
                  SyncActionButton(
                    label: '连接并保存',
                    icon: Icons.check_rounded,
                    onPressed: _saving ? null : _save,
                    primary: true,
                    busy: _saving,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}
