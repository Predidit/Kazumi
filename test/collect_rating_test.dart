import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_rating.dart';
import 'package:kazumi/services/storage/bangumi_interest_store.dart';

void main() {
  final store = BangumiInterestStore.instance;
  Future<void> save(int rate) => store.begin(1).commit({1: _interest(rate)});
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('kazumi_rating_');
    Hive.init(directory.path);
    store.initialize(await Hive.openBox<Map>('bangumiInterests'));
  });
  setUp(store.clear);
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('personal rating takes priority; invalid ratings fall back', () {
    for (final average in [0.0, 8.2]) {
      final item = BangumiItem.fromJson({
        'id': 1,
        'name': 'Example',
        'images': <String, String>{},
        'rating': {'score': average},
      });
      for (final rate in [0, -1, 6, 11]) {
        expect(
          collectRatingLabel(item, interest: _interest(rate)),
          rate == 6
              ? '我的评分 6 分'
              : average == 0
              ? null
              : '平均分 8.2 分',
        );
      }
    }
  });

  test('collection parsing separates personal and community scores', () {
    final remote = BangumiCollection.fromJson({
      'subject_id': 1,
      'type': 2,
      'rate': 6,
      'updated_at': '2026-12-10T00:00:00Z',
      'subject': {'id': 1, 'score': 8.2},
    });
    expect(remote.interest!.personalRating, 6);
    expect(remote.toBangumiItem().ratingScore, 8.2);
  });

  test('only changing accounts clears personal data', () async {
    await store.setAccount('first');
    await save(6);
    await store.setAccount('first');
    expect(store.get(1)!.rate, 6);
    await store.setAccount('second');
    expect(store.get(1), isNull);
  });

  test('late writes cannot restore a cleared account', () async {
    final write = store.begin(1);
    final clearing = store.clear();
    await write.commit({1: _interest(6)});
    await clearing;
    expect(store.get(1), isNull);
  });

  test('requests during account commit are invalidated', () async {
    final started = Completer<void>();
    final ready = Completer<void>();
    final switching = store.setAccount(
      'second',
      commit: () {
        started.complete();
        return ready.future;
      },
    );
    await started.future;
    final write = store.begin(1);
    ready.complete();
    await switching;
    await write.commit({1: _interest(6)});
    expect(store.get(1), isNull);
  });

  test('batch writes preserve newer ratings and notify once', () async {
    final batch = store.begin();
    await save(9);
    var notifications = 0;
    void changed() => notifications++;
    store.addListener(changed);
    try {
      await batch.commit({1: _interest(6), 2: _interest(7), 3: _interest(8)});
      expect(store.get(1)!.rate, 9);
      expect(store.get(2)!.rate, 7);
      expect(store.get(3)!.rate, 8);
      expect(notifications, 1);
      await store.begin().commit({2: _interest(7), 3: _interest(8)});
      expect(notifications, 1);
      await store.begin().commit({2: null, 3: null});
      expect(store.get(2), isNull);
      expect(store.get(3), isNull);
      expect(notifications, 2);
    } finally {
      store.removeListener(changed);
    }
  });

  test('unchanged ratings still synchronize comment and tag changes', () async {
    await save(6);
    final changed = BangumiInterest.fromJson({
      ..._interest(6).toJson(),
      'comment': 'Changed',
      'tags': ['Updated'],
    });
    await store.begin(1).commit({1: changed});
    expect(store.get(1)!.toJson(), changed.toJson());
  });
}

BangumiInterest _interest(int rate) => BangumiInterest.mergeLocalSubmission(
  rate: rate,
  comment: 'Review',
  tags: ['Example'],
);
