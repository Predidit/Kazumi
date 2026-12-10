import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';

class BangumiInterestStore extends ChangeNotifier {
  static final instance = BangumiInterestStore();

  final _writes = AsyncSerialQueue();
  Box<Map>? _box;
  final _revisions = <int, int>{};
  Map<int, int> get revisions => Map.of(_revisions);
  int revision(int subjectId) => _revisions[subjectId] ?? 0;
  int _session = 0;
  int get session => _session;
  Iterable<int> get subjectIds => _box?.keys.whereType<int>() ?? const <int>[];

  void initialize(Box<Map> box) => _box = box;

  BangumiInterest? get(int subjectId) {
    final data = _box?.get(subjectId);
    return data == null
        ? null
        : BangumiInterest.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> put(
    int subjectId,
    BangumiInterest? interest, {
    required int session,
    int? expectedRevision,
  }) => _writes.run(() async {
    if (session != _session ||
        (expectedRevision != null && expectedRevision != revision(subjectId))) {
      return;
    }
    final box = _box!;
    final data = interest?.toJson();
    if (jsonEncode(box.get(subjectId)) == jsonEncode(data)) return;
    if (data == null) {
      await box.delete(subjectId);
    } else {
      await box.put(subjectId, data);
    }
    _revisions[subjectId] = revision(subjectId) + 1;
    notifyListeners();
  });

  Future<void> setAccount(String username, {Future<void> Function()? commit}) =>
      _writes.run(() async {
        final box = _box!;
        if (box.get('account')?['username'] == username) {
          await commit?.call();
          return;
        }
        _session++;
        try {
          await box.clear();
          _revisions.clear();
          await box.put('account', {'username': username});
          await commit?.call();
        } finally {
          // Reject requests started before the credential change completed.
          _session++;
          notifyListeners();
        }
      });

  Future<void> clear() async {
    _session++;
    await _writes.run(() async {
      await _box!.clear();
      _revisions.clear();
      notifyListeners();
    });
  }
}
