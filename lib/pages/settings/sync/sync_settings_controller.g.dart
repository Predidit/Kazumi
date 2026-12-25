// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sync_settings_controller.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$SyncSettingsController on _SyncSettingsController, Store {
  late final _$_hasTokenAtom = Atom(
    name: '_SyncSettingsController._hasToken',
    context: context,
  );

  bool get hasToken {
    _$_hasTokenAtom.reportRead();
    return super._hasToken;
  }

  @override
  bool get _hasToken => hasToken;

  @override
  set _hasToken(bool value) {
    _$_hasTokenAtom.reportWrite(value, super._hasToken, () {
      super._hasToken = value;
    });
  }

  late final _$_webDavUrlAtom = Atom(
    name: '_SyncSettingsController._webDavUrl',
    context: context,
  );

  String get webDavUrl {
    _$_webDavUrlAtom.reportRead();
    return super._webDavUrl;
  }

  @override
  String get _webDavUrl => webDavUrl;

  @override
  set _webDavUrl(String value) {
    _$_webDavUrlAtom.reportWrite(value, super._webDavUrl, () {
      super._webDavUrl = value;
    });
  }

  late final _$_progressAtom = Atom(
    name: '_SyncSettingsController._progress',
    context: context,
  );

  SyncProgress? get progress {
    _$_progressAtom.reportRead();
    return super._progress;
  }

  @override
  SyncProgress? get _progress => progress;

  @override
  set _progress(SyncProgress? value) {
    _$_progressAtom.reportWrite(value, super._progress, () {
      super._progress = value;
    });
  }

  late final _$_enablingAtom = Atom(
    name: '_SyncSettingsController._enabling',
    context: context,
  );

  SyncItem? get enabling {
    _$_enablingAtom.reportRead();
    return super._enabling;
  }

  @override
  SyncItem? get _enabling => enabling;

  @override
  set _enabling(SyncItem? value) {
    _$_enablingAtom.reportWrite(value, super._enabling, () {
      super._enabling = value;
    });
  }

  late final _$_connectingWebDavAtom = Atom(
    name: '_SyncSettingsController._connectingWebDav',
    context: context,
  );

  bool get connectingWebDav {
    _$_connectingWebDavAtom.reportRead();
    return super._connectingWebDav;
  }

  @override
  bool get _connectingWebDav => connectingWebDav;

  @override
  set _connectingWebDav(bool value) {
    _$_connectingWebDavAtom.reportWrite(value, super._connectingWebDav, () {
      super._connectingWebDav = value;
    });
  }

  late final _$_webDavErrorAtom = Atom(
    name: '_SyncSettingsController._webDavError',
    context: context,
  );

  String? get webDavError {
    _$_webDavErrorAtom.reportRead();
    return super._webDavError;
  }

  @override
  String? get _webDavError => webDavError;

  @override
  set _webDavError(String? value) {
    _$_webDavErrorAtom.reportWrite(value, super._webDavError, () {
      super._webDavError = value;
    });
  }

  late final _$toggleAsyncAction = AsyncAction(
    '_SyncSettingsController.toggle',
    context: context,
  );

  @override
  Future<void> toggle(SyncItem item, bool enabled) {
    return _$toggleAsyncAction.run(() => super.toggle(item, enabled));
  }

  late final _$_syncAsyncAction = AsyncAction(
    '_SyncSettingsController._sync',
    context: context,
  );

  @override
  Future<void> _sync(Set<SyncItem> items) {
    return _$_syncAsyncAction.run(() => super._sync(items));
  }

  late final _$_SyncSettingsControllerActionController = ActionController(
    name: '_SyncSettingsController',
    context: context,
  );

  @override
  void _loadSettings() {
    final _$actionInfo = _$_SyncSettingsControllerActionController.startAction(
      name: '_SyncSettingsController._loadSettings',
    );
    try {
      return super._loadSettings();
    } finally {
      _$_SyncSettingsControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  void clearResult() {
    final _$actionInfo = _$_SyncSettingsControllerActionController.startAction(
      name: '_SyncSettingsController.clearResult',
    );
    try {
      return super.clearResult();
    } finally {
      _$_SyncSettingsControllerActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''

    ''';
  }
}
