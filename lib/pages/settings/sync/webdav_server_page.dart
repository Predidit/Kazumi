import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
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
  bool _obscurePassword = true;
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
        child: SettingsDetailScaffold(
          title: const Text('WebDAV'),
          subtitle: const Text('凭据仅保存在本机'),
          actions: settingsDetailActions(context),
          body: Form(
            key: _formKey,
            onChanged: () {
              if (_error != null && !_saving) {
                setState(() => _error = null);
              }
            },
            child: SettingsList(
              maxWidth: 1000,
              sections: [
                SettingsSection(
                  tiles: [
                    SettingsTile.textField(
                      controller: _url,
                      title: const Text('地址'),
                      hintText: 'https://example.com/dav/',
                      enabled: !_saving,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      validator: _validateUrl,
                    ),
                    SettingsTile.textField(
                      controller: _username,
                      title: const Text('用户名'),
                      enabled: !_saving,
                      textInputAction: TextInputAction.next,
                    ),
                    SettingsTile.textField(
                      controller: _password,
                      title: const Text('密码或应用授权码'),
                      obscureText: _obscurePassword,
                      enabled: !_saving,
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? '显示密码或应用授权码'
                            : '隐藏密码或应用授权码',
                        onPressed: _saving
                            ? null
                            : () => setState(
                                () => _obscurePassword = !_obscurePassword),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                        ),
                      ),
                      onSubmitted: (_) => _save(),
                    ),
                  ],
                  bottomInfo: _error == null
                      ? null
                      : Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                ),
                CustomSettingsSection(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 16,
                      end: 16,
                      bottom: 16,
                    ),
                    child: SyncActions(
                      children: [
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
                ),
              ],
            ),
          ),
        ),
      );
}
