// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'bangumi_sync_service.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$BangumiSyncService on _BangumiSyncService, Store {
  late final _$_usernameAtom = Atom(
    name: '_BangumiSyncService._username',
    context: context,
  );

  @override
  String get _username {
    _$_usernameAtom.reportRead();
    return super._username;
  }

  @override
  set _username(String value) {
    _$_usernameAtom.reportWrite(value, super._username, () {
      super._username = value;
    });
  }

  late final _$_verifiedTokenAtom = Atom(
    name: '_BangumiSyncService._verifiedToken',
    context: context,
  );

  @override
  String? get _verifiedToken {
    _$_verifiedTokenAtom.reportRead();
    return super._verifiedToken;
  }

  @override
  set _verifiedToken(String? value) {
    _$_verifiedTokenAtom.reportWrite(value, super._verifiedToken, () {
      super._verifiedToken = value;
    });
  }

  late final _$_isConnectingAtom = Atom(
    name: '_BangumiSyncService._isConnecting',
    context: context,
  );

  bool get isConnecting {
    _$_isConnectingAtom.reportRead();
    return super._isConnecting;
  }

  @override
  bool get _isConnecting => isConnecting;

  @override
  set _isConnecting(bool value) {
    _$_isConnectingAtom.reportWrite(value, super._isConnecting, () {
      super._isConnecting = value;
    });
  }

  late final _$_lastErrorAtom = Atom(
    name: '_BangumiSyncService._lastError',
    context: context,
  );

  String? get lastError {
    _$_lastErrorAtom.reportRead();
    return super._lastError;
  }

  @override
  String? get _lastError => lastError;

  @override
  set _lastError(String? value) {
    _$_lastErrorAtom.reportWrite(value, super._lastError, () {
      super._lastError = value;
    });
  }

  @override
  String toString() {
    return '''

    ''';
  }
}
