import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' show IconData, Icons;
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/sync/bangumi_sync_service.dart';
import 'package:kazumi/services/sync/danmaku_shield_sync_service.dart';
import 'package:kazumi/services/sync/webdav.dart';
import 'package:mobx/mobx.dart';

part 'sync_settings_controller.g.dart';

class SyncSettingsController = _SyncSettingsController
    with _$SyncSettingsController;

enum SyncItem {
  bangumi('追番状态', 'Bangumi · 修改时自动同步', Icons.bookmarks_rounded),
  history('观看记录', 'WebDAV · 自动同步', Icons.history_rounded),
  danmakuShield('弹幕屏蔽词', 'WebDAV · 自动同步', Icons.filter_alt_rounded),
  collect('收藏', 'WebDAV', Icons.favorite_rounded);

  const SyncItem(this.label, this._description, this.icon);

  final String label;
  final String _description;
  final IconData icon;

  static const webDav = [history, danmakuShield, collect];

  String get _connectionError =>
      this == bangumi ? 'Bangumi 连接失败' : 'WebDAV 连接失败';

  SettingKey<bool> get _key => switch (this) {
        bangumi => SettingsKeys.bangumiSyncEnable,
        history => SettingsKeys.webDavEnableHistory,
        danmakuShield => SettingsKeys.webDavEnableDanmakuShield,
        collect => SettingsKeys.webDavEnableCollect,
      };
}

/// In run order: the collection merges before Bangumi and uploads after it.
enum _SyncStep {
  history(SyncItem.history, '合并各设备的观看记录'),
  danmakuShield(SyncItem.danmakuShield, '合并各设备的屏蔽词'),
  collect(SyncItem.collect, '合并本地与云端收藏'),
  bangumi(SyncItem.bangumi, '正在连接 Bangumi'),
  upload(SyncItem.collect, '上传合并后的收藏');

  const _SyncStep(this.item, this.detail);

  final SyncItem item;
  final String detail;
}

class SyncProgress {
  const SyncProgress({
    required this.item,
    required this.step,
    required this.steps,
    required this.detail,
    this.value,
  });

  final SyncItem item;
  final int step;
  final int steps;
  final String detail;

  /// Null while the total is unknown.
  final double? value;
}

/// Lives as long as the app, so a run continues after its page closes.
abstract class _SyncSettingsController with Store {
  _SyncSettingsController(this._collect, this._webDav, this._danmakuShieldSync);

  static const _localSyncError = '无法读写本地同步文件，请检查存储空间和读写权限后重试。';

  final CollectController _collect;
  final WebDav _webDav;
  final DanmakuShieldSyncService _danmakuShieldSync;
  final _bangumi = BangumiSyncService();

  final _enabled = ObservableSet<SyncItem>();
  final _synced = ObservableSet<SyncItem>();
  final _errors = ObservableMap<SyncItem, String>();
  final _steps = ObservableList<_SyncStep>();
  int _index = 0;
  int _viewerCount = 0;
  StreamSubscription<void>? _settingsSubscription;

  @readonly
  bool _hasToken = false;

  @readonly
  String _webDavUrl = '';

  @readonly
  SyncProgress? _progress;

  @readonly
  SyncItem? _enabling;

  @readonly
  bool _connectingWebDav = false;

  @readonly
  String? _webDavError;

  bool get canSync => _enabled.isNotEmpty && _enabling == null;

  String get status {
    if (!_hasToken && _webDavUrl.isEmpty) return '尚未连接服务';
    if (_progress != null) return '正在同步，请保持应用开启';
    if (_errors.isNotEmpty) return _synced.isEmpty ? '同步未完成' : '部分内容未同步';
    if (_synced.isNotEmpty) return '同步完成';
    return _enabled.isEmpty ? '未开启' : '已开启 ${_enabled.length} 项';
  }

  bool isEnabled(SyncItem item) => _enabled.contains(item);

  bool isLocked(SyncItem item) => _enabling != null || _progress?.item == item;

  String? errorOf(SyncItem item) => _errors[item];

  String descriptionOf(SyncItem item) {
    if (_enabling == item) return '正在连接…';
    if (_progress?.item == item) return '正在同步…';
    if (isEnabled(item) &&
        _steps.skip(_index + 1).any((step) => step.item == item)) {
      return '等待中';
    }
    return _synced.contains(item) ? '已同步' : item._description;
  }

  // Route swaps can briefly attach two page instances.
  void attach() {
    _viewerCount++;
    _settingsSubscription ??= GStorage.watchSettings([
      SettingsKeys.bangumiAccessToken,
      SettingsKeys.webDavURL,
      SettingsKeys.webDavEnable,
      for (final item in SyncItem.values) item._key,
    ]).listen((_) => _loadSettings());
    _loadSettings();
  }

  void detach() {
    if (--_viewerCount > 0) return;
    _settingsSubscription?.cancel();
    _settingsSubscription = null;
    clearResult();
  }

  @action
  void _loadSettings() {
    _hasToken =
        GStorage.getSetting(SettingsKeys.bangumiAccessToken).trim().isNotEmpty;
    _webDavUrl = GStorage.getSetting(SettingsKeys.webDavURL).trim();
    final webDavEnabled =
        _webDavUrl.isNotEmpty && GStorage.getSetting(SettingsKeys.webDavEnable);
    _enabled
      ..clear()
      ..addAll(SyncItem.values.where((item) =>
          (item == SyncItem.bangumi ? _hasToken : webDavEnabled) &&
          GStorage.getSetting(item._key)));
  }

  @action
  void clearResult() {
    if (_progress != null) return;
    _synced.clear();
    _errors.clear();
    _webDavError = null;
  }

  Future<bool> _connectWebDav(Future<void> Function() connect) async {
    _connectingWebDav = true;
    _webDavError = null;
    try {
      await connect();
      return true;
    } catch (e) {
      KazumiLogger().w('WebDav: connection from settings failed', error: e);
      _webDavError =
          e is FileSystemException ? _localSyncError : '连接失败，请检查网络或服务器配置';
      return false;
    } finally {
      _connectingWebDav = false;
    }
  }

  @action
  Future<void> toggle(SyncItem item, bool enabled) async {
    if (_enabling != null) return;
    clearResult();
    _errors.remove(item);
    if (enabled) _enabling = item;
    final applied = item == SyncItem.bangumi
        ? await _toggleBangumi(enabled)
        : await _toggleWebDav(item, enabled);
    _enabling = null;
    if (!applied) {
      _errors[item] = item == SyncItem.bangumi
          ? item._connectionError
          : _webDavError ?? item._connectionError;
    }
    if (applied && enabled && item == SyncItem.danmakuShield) {
      await _sync({item});
    }
  }

  Future<bool> _toggleBangumi(bool enabled) async {
    try {
      await _bangumi.setEnabled(enabled);
      return true;
    } catch (e) {
      KazumiLogger().w('Bangumi: failed to toggle sync', error: e);
      return false;
    }
  }

  Future<bool> _toggleWebDav(SyncItem item, bool enabled) async {
    if (enabled &&
        !GStorage.getSetting(SettingsKeys.webDavEnable) &&
        !await _connectWebDav(() => _webDav.setEnabled(true))) {
      return false;
    }
    await GStorage.putSetting(item._key, enabled);
    _loadSettings();
    if (!SyncItem.webDav.any(isEnabled)) await _webDav.setEnabled(false);
    return true;
  }

  Future<void> sync() => _sync(_enabled);

  @action
  Future<void> _sync(Set<SyncItem> items) async {
    const collections = {SyncItem.collect, SyncItem.bangumi};
    _steps.addAll(_SyncStep.values.where((step) => step == _SyncStep.upload
        ? items.containsAll(collections)
        : items.contains(step.item)));
    if (_progress != null || _steps.isEmpty) return;
    clearResult();
    bool? webDavReady;
    for (_index = 0; _index < _steps.length; _index++) {
      final step = _steps[_index];
      final item = step.item;
      // Settings stay editable during a run.
      _loadSettings();
      if (!isEnabled(item)) continue;
      if (step == _SyncStep.upload && !_synced.containsAll(collections)) {
        continue;
      }
      _report(step.detail);
      if (item != SyncItem.bangumi) {
        webDavReady ??= await _connectWebDav(() => !_webDav.initialized
            ? _webDav.init()
            : _webDav.isHistorySyncing
                ? Future.value()
                : _webDav.ping());
      }
      final error = item == SyncItem.bangumi || webDavReady!
          ? await _run(step)
          : _webDavError ?? item._connectionError;
      if (error == null) {
        _synced.add(item);
      } else {
        _synced.remove(item);
        _errors[item] = error;
      }
    }
    _steps.clear();
    _progress = null;
    if (_viewerCount == 0) KazumiDialog.showToast(message: status);
  }

  void _report(String detail, [double? value]) {
    _progress = SyncProgress(
      item: _steps[_index].item,
      step: _index + 1,
      steps: _steps.length,
      detail: detail,
      value: value,
    );
  }

  Future<String?> _run(_SyncStep step) async {
    String? error;
    void onError(String message) => error = message;
    try {
      switch (step) {
        case _SyncStep.history:
          await _webDav.syncHistory();
        case _SyncStep.danmakuShield:
          await _danmakuShieldSync.sync();
        case _SyncStep.collect:
          await _collect.syncCollectibles(onError: onError);
        case _SyncStep.bangumi:
          await _collect.syncCollectiblesBangumi(
            onError: onError,
            onProgress: (message, current, total) => total > 0
                ? _report('$message · $current / $total', current / total)
                : _report(message),
          );
          if (error != null && _bangumi.lastError != null) {
            error = step.item._connectionError;
          }
        case _SyncStep.upload:
          await _collect.uploadCollectiblesToWebDav(onError: onError);
      }
    } catch (e) {
      KazumiLogger().w('Sync: ${step.name} failed', error: e);
      error = step.item != SyncItem.bangumi && e is FileSystemException
          ? _localSyncError
          : '同步失败，请检查网络或服务器配置';
    }
    return error;
  }
}
