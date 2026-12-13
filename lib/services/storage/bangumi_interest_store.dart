import 'dart:convert';

import 'package:hive_ce/hive.dart';
import 'package:mobx/mobx.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/utils/async_session.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';

class BangumiInterestStore {
  static final instance = BangumiInterestStore();
  final _changes = Atom(name: 'BangumiInterestStore.reviews');
  final _writes = AsyncSerialQueue();
  final _sessions = AsyncSessionOwner();
  late AsyncSession _session = _sessions.begin();
  AsyncSession get session => _session;
  Box<Map>? _box;
  bool Function() _isEnabled = () => true;
  bool get enabled => _isEnabled();
  final _revisions = <int, int>{};

  void initialize(Box<Map> box, {bool Function()? enabled}) {
    _box = box;
    _isEnabled = enabled ?? () => true;
  }

  BangumiInterest? get(int subjectId) {
    _changes.reportObserved();
    if (!enabled) return null;
    final data = _box?.get(subjectId);
    return data == null
        ? null
        : BangumiInterest.fromJson(Map<String, dynamic>.from(data));
  }

  BangumiInterestWrite begin([int? subjectId]) => BangumiInterestWrite._(
    this,
    session,
    subjectId == null
        ? Map.of(_revisions)
        : {subjectId: _revisions[subjectId] ?? 0},
  );

  Future<void> _commit(
    BangumiInterestWrite write,
    Map<int, BangumiInterest?> changes,
  ) => _writes.run(() async {
    if (!enabled || !write._session.isActive) return;
    final values = <int, Map>{};
    final deleted = <int>[];
    for (final entry in changes.entries) {
      final id = entry.key;
      if ((_revisions[id] ?? 0) != (write._revisions[id] ?? 0)) continue;
      final data = entry.value?.toJson();
      if (jsonEncode(_box!.get(id)) == jsonEncode(data)) continue;
      if (data == null) {
        deleted.add(id);
      } else {
        values[id] = data;
      }
    }
    if (values.isEmpty && deleted.isEmpty) return;
    if (values.isNotEmpty) await _box!.putAll(values);
    if (deleted.isNotEmpty) await _box!.deleteAll(deleted);
    for (final id in [...values.keys, ...deleted]) {
      _revisions[id] = (_revisions[id] ?? 0) + 1;
    }
    _changes.reportChanged();
  });

  Future<void> setAccount(String username, {Future<void> Function()? commit}) =>
      _writes.run(() async {
        if (_box!.get('account')?['username'] == username) {
          await commit?.call();
          return;
        }
        _session = _sessions.begin();
        try {
          await _box!.clear();
          _revisions.clear();
          await _box!.put('account', {'username': username});
          await commit?.call();
        } finally {
          _session = _sessions.begin();
          _changes.reportChanged();
        }
      });

  Future<void> clear() async {
    _sessions.cancel();
    await _writes.run(() async {
      try {
        await _box!.clear();
        _revisions.clear();
      } finally {
        _session = _sessions.begin();
        _changes.reportChanged();
      }
    });
  }
}

class BangumiInterestWrite {
  BangumiInterestWrite._(this._store, this._session, this._revisions);
  final BangumiInterestStore _store;
  final AsyncSession _session;
  final Map<int, int> _revisions;
  Future<void> commit(Map<int, BangumiInterest?> changes) =>
      _store._commit(this, changes);
}
