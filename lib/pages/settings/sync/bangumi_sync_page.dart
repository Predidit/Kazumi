import 'package:card_settings_ui/card_settings_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:mobx/mobx.dart' as mobx;
import 'package:url_launcher/url_launcher.dart';

import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_detail_actions.dart';
import 'package:kazumi/modules/bangumi/sync_priority.dart';
import 'package:kazumi/pages/settings/sync/sync_settings_widgets.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/sync/bangumi_sync_service.dart';

class BangumiSyncPage extends StatefulWidget {
  const BangumiSyncPage({super.key});

  @override
  State<BangumiSyncPage> createState() => _BangumiSyncPageState();
}

class _BangumiSyncPageState extends State<BangumiSyncPage> {
  final _token = TextEditingController(
      text: GStorage.getSetting(SettingsKeys.bangumiAccessToken));
  final _bangumi = BangumiSyncService();
  late final bool _connected = _token.text.trim().isNotEmpty;
  late String? _error = _bangumi.lastError;
  late final mobx.ReactionDisposer _stopWatchingErrors;
  bool _obscureToken = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _stopWatchingErrors = mobx.reaction(
      (_) => _bangumi.lastError,
      (error) => setState(() => _error = error),
    );
  }

  @override
  void dispose() {
    _stopWatchingErrors();
    _token.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_token.text.trim().isEmpty) {
      setState(() => _error = '请填写 Access Token');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _bangumi.saveToken(_token.text);
    } catch (e) {
      _error = '${BangumiSyncService.describeError(e)}。修改未保存';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (_error != null) return;
    KazumiDialog.showToast(message: '已连接 ${_bangumi.username}');
    context.pop();
  }

  Future<void> _getToken() async {
    bool opened;
    try {
      opened = await launchUrl(
        Uri.parse('https://next.bgm.tv/demo/access-token'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      setState(() => _error = '无法打开浏览器，请稍后重试');
    }
  }

  Future<void> _put<T>(SettingKey<T> key, T value) async {
    await GStorage.putSetting(key, value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Observer(builder: _buildPage);

  Widget _buildPage(BuildContext context) {
    final showToast =
        GStorage.getSetting(SettingsKeys.bangumiImmediateSyncToastEnable);
    final priority = BangumiSyncPriority.fromValue(
      GStorage.getSetting(SettingsKeys.bangumiSyncPriority),
    );
    return PopScope(
      canPop: !_saving,
      child: SettingsDetailScaffold(
        title: const Text('Bangumi'),
        subtitle: Text(
          _bangumi.initialized
              ? _bangumi.username
              : _connected
                  ? '尚未验证'
                  : '尚未连接',
        ),
        actions: settingsDetailActions(context),
        body: SettingsList(
          maxWidth: 1000,
          sections: [
            if (_connected) ...[
              SettingsSection(
                tiles: [
                  SettingsTile.switchTile(
                    title: const Text('同步结果提示'),
                    description: const Text('修改追番状态后显示'),
                    initialValue: showToast,
                    onToggle: (value) => _put(
                        SettingsKeys.bangumiImmediateSyncToastEnable,
                        value ?? !showToast),
                  ),
                ],
              ),
              SettingsSection(
                title: const Text('状态冲突时'),
                tiles: [
                  SettingsTile<BangumiSyncPriority>.radioTile(
                    title: const Text('保留最近更新'),
                    description: const Text('比较两边的更新时间'),
                    radioValue: BangumiSyncPriority.timeFirst,
                    groupValue: priority,
                    onChanged: (value) {
                      if (value != null) {
                        _put(SettingsKeys.bangumiSyncPriority, value.value);
                      }
                    },
                  ),
                  SettingsTile<BangumiSyncPriority>.radioTile(
                    title: const Text('保留本机'),
                    description: const Text('覆盖 Bangumi 上的状态'),
                    radioValue: BangumiSyncPriority.localFirst,
                    groupValue: priority,
                    onChanged: (value) {
                      if (value != null) {
                        _put(SettingsKeys.bangumiSyncPriority, value.value);
                      }
                    },
                  ),
                  SettingsTile<BangumiSyncPriority>.radioTile(
                    title: const Text('保留 Bangumi'),
                    description: const Text('覆盖本机的状态'),
                    radioValue: BangumiSyncPriority.bangumiFirst,
                    groupValue: priority,
                    onChanged: (value) {
                      if (value != null) {
                        _put(SettingsKeys.bangumiSyncPriority, value.value);
                      }
                    },
                  ),
                ],
              ),
            ],
            SettingsSection(
              title: _connected ? const Text('授权码') : null,
              tiles: [
                SettingsTile.textField(
                  controller: _token,
                  title: const Text('Access Token'),
                  obscureText: _obscureToken,
                  enabled: !_saving,
                  errorText: _error,
                  suffixIcon: IconButton(
                    tooltip: _obscureToken
                        ? '显示 Access Token'
                        : '隐藏 Access Token',
                    onPressed: _saving
                        ? null
                        : () => setState(() => _obscureToken = !_obscureToken),
                    icon: Icon(
                      _obscureToken
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                    ),
                  ),
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _save(),
                ),
              ],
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
                      label: '获取授权码',
                      icon: Icons.open_in_new_rounded,
                      onPressed: _saving ? null : _getToken,
                    ),
                    SyncActionButton(
                      label: '验证并保存',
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
    );
  }
}
