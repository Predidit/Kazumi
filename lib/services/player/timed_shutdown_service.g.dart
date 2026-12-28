// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'timed_shutdown_service.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$TimedShutdownService on _TimedShutdownService, Store {
  late final _$_remainingSecondsAtom = Atom(
    name: '_TimedShutdownService._remainingSeconds',
    context: context,
  );

  int get remainingSeconds {
    _$_remainingSecondsAtom.reportRead();
    return super._remainingSeconds;
  }

  @override
  int get _remainingSeconds => remainingSeconds;

  @override
  set _remainingSeconds(int value) {
    _$_remainingSecondsAtom.reportWrite(value, super._remainingSeconds, () {
      super._remainingSeconds = value;
    });
  }

  late final _$_setMinutesAtom = Atom(
    name: '_TimedShutdownService._setMinutes',
    context: context,
  );

  int get setMinutes {
    _$_setMinutesAtom.reportRead();
    return super._setMinutes;
  }

  @override
  int get _setMinutes => setMinutes;

  @override
  set _setMinutes(int value) {
    _$_setMinutesAtom.reportWrite(value, super._setMinutes, () {
      super._setMinutes = value;
    });
  }

  late final _$_TimedShutdownServiceActionController = ActionController(
    name: '_TimedShutdownService',
    context: context,
  );

  @override
  void start(int minutes, {VoidCallback? onExpired}) {
    final _$actionInfo = _$_TimedShutdownServiceActionController.startAction(
      name: '_TimedShutdownService.start',
    );
    try {
      return super.start(minutes, onExpired: onExpired);
    } finally {
      _$_TimedShutdownServiceActionController.endAction(_$actionInfo);
    }
  }

  @override
  void cancel() {
    final _$actionInfo = _$_TimedShutdownServiceActionController.startAction(
      name: '_TimedShutdownService.cancel',
    );
    try {
      return super.cancel();
    } finally {
      _$_TimedShutdownServiceActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''

    ''';
  }
}
