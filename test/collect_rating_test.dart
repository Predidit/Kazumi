import 'dart:async';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/card/bangumi_rating_chart.dart';
import 'package:kazumi/modules/bangumi/bangumi_collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_layout.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_rating.dart';
import 'package:kazumi/services/storage/bangumi_interest_store.dart';
import 'package:kazumi/modules/collect/collect_type.dart';
import 'package:kazumi/pages/collect/collect_library_view.dart';

void main() {
  final interests = BangumiInterestStore.instance;
  Future<void> save(int rate) =>
      interests.put(1, _interest(rate), session: interests.session);
  late Directory directory;
  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('kazumi_rating_');
    Hive.init(directory.path);
    Hive.registerAdapter(BangumiItemAdapter(), override: true);
    interests.initialize(await Hive.openBox<Map>('bangumiInterests'));
  });
  setUp(() => interests.clear());
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });
  test('personal score overrides missing average', () async {
    final item = _item(average: 0);
    await save(6);
    expect(
      collectRatingLabel(item, interest: interests.get(item.id)),
      '我的评分 6 分',
    );
    expect(item.ratingScore, 0);
  });

  test('invalid personal scores fall back to average', () {
    for (final rate in [null, 0, -1, 11]) {
      final interest = rate == null ? null : _interest(rate);
      expect(collectRatingLabel(_item(), interest: interest), '平均分 8.2 分');
      expect(collectRatingLabel(_item(average: 0), interest: interest), isNull);
    }
  });

  test('remote collections keep personal and community ratings', () {
    final remote = BangumiCollection.fromJson({
      'subject_id': 1,
      'type': 2,
      'rate': 6,
      'updated_at': '2026-12-10T00:00:00Z',
      'subject': {'id': 1, 'name': 'Example', 'score': 8.2},
    }).toBangumiItem();
    expect(remote.interest!.personalRating, 6);
    expect(remote.ratingScore, 8.2);
    expect(collectRatingLabel(remote, interest: remote.interest), '我的评分 6 分');
  });

  test('ratings survive subject replacement and reopening', () async {
    var subjects = await Hive.openBox<BangumiItem>('subjects');
    await subjects.put(1, _item());
    await save(6);
    await subjects.put(1, _item(average: 7)..interest = _interest(9));
    await subjects.close();
    await Hive.box<Map>('bangumiInterests').close();
    interests.initialize(await Hive.openBox<Map>('bangumiInterests'));
    subjects = await Hive.openBox<BangumiItem>('subjects');
    expect(subjects.get(1)!.interest, isNull);
    expect(interests.get(1)!.personalRating, 6);
    expect(subjects.get(1)!.ratingScore, 7);
    await subjects.close();
  });

  test('only a different account clears reviews', () async {
    await interests.setAccount('first-user');
    await save(6);
    await interests.setAccount('first-user');
    expect(interests.get(1)!.rate, 6);
    await interests.setAccount('second-user');
    expect(interests.get(1), isNull);
  });

  test('requests during account commit cannot restore old data', () async {
    final started = Completer<void>();
    final ready = Completer<void>();
    final switching = interests.setAccount(
      'second-user',
      commit: () {
        started.complete();
        return ready.future;
      },
    );
    await started.future;
    final stale = interests.put(1, _interest(6), session: interests.session);
    ready.complete();
    await Future.wait([switching, stale]);
    expect(interests.get(1), isNull);
  });

  test('comment and tag updates leave other subjects unchanged', () async {
    await interests.put(2, _interest(9), session: interests.session);
    for (final change in [
      {'comment': 'Changed review'},
      {
        'tags': ['Changed tag'],
      },
      {'rate': 0, 'comment': '', 'tags': <String>[]},
    ]) {
      final remote = BangumiInterest.fromJson({
        ..._interest(6).toJson(),
        ...change,
      });
      await interests.put(1, remote, session: interests.session);
      expect(interests.get(1)!.toJson(), remote.toJson());
      expect(interests.get(2)!.rate, 9);
    }
  });

  test('late fetches cannot overwrite a newer submitted rating', () async {
    await save(6);
    final revision = interests.revision(1);
    await save(9);
    await interests.put(
      1,
      _interest(6),
      session: interests.session,
      expectedRevision: revision,
    );
    expect(interests.get(1)!.rate, 9);
  });

  test('queued old writes cannot repopulate a cleared account', () async {
    final session = interests.session;
    final write = interests.put(1, _interest(6), session: session);
    final clearing = interests.clear();
    final late = interests.put(1, _interest(9), session: session);
    await Future.wait([write, clearing, late]);
    expect(interests.get(1), isNull);
    await interests.put(1, _interest(9), session: session);
    expect(interests.get(1), isNull);
    await save(5);
    expect(interests.get(1)!.rate, 5);
  });

  test('unchanged reviews do not notify again', () async {
    await save(6);
    var changes = 0;
    void onChange() => changes++;
    interests.addListener(onChange);
    try {
      final same = BangumiInterest.fromJson(interests.get(1)!.toJson());
      await interests.put(1, same, session: interests.session);
      expect(changes, 0);
      await interests.put(1, null, session: interests.session);
      expect(changes, 1);
    } finally {
      interests.removeListener(onChange);
    }
  });

  for (final layout in CollectLayout.values) {
    for (final width in [400.0, 1200.0]) {
      testWidgets('${layout.name} ($width): edits and clearing refresh', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final item = _item();
        for (final rate in [0, 6, 9, 0]) {
          await tester.runAsync(() => save(rate));
          await _showCollection(tester, item, layout: layout);
          expect(tester.takeException(), isNull);
          final expected = rate == 0 ? '平均分 8.2 分' : '我的评分 $rate 分';
          expect(find.text(expected), findsOneWidget);
          if (rate > 0) expect(find.textContaining('8.2'), findsNothing);
        }
        await _showCollection(tester, item, layout: layout, showRating: false);
        expect(find.textContaining('平均分'), findsNothing);
        expect(find.textContaining('我的评分'), findsNothing);
      });
    }
  }

  testWidgets('clearing account refreshes the collection', (tester) async {
    await tester.runAsync(() => save(6));
    await _showCollection(tester, _item(), layout: CollectLayout.list);
    expect(find.textContaining('我的评分 6'), findsOneWidget);
    await tester.runAsync(interests.clear);
    await tester.pumpAndSettle();
    expect(find.textContaining('我的评分'), findsNothing);
    expect(find.textContaining('平均分 8.2'), findsOneWidget);
  });

  for (final (votes, counts) in [
    (100, List.filled(10, 10)),
    (0, <int>[]),
    (0, [3, 2]),
    (0, List.filled(10, 0)),
  ]) {
    testWidgets('chart: $votes votes, counts $counts', (tester) async {
      final item = _item()..votes = votes;
      await tester.runAsync(() => save(6));
      item.votesCount = counts;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BangumiRatingChart(bangumiItem: item)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final chart = tester.widget<BarChart>(find.byType(BarChart));
      final groups = chart.data.barGroups;
      expect(groups, hasLength(10));
      for (var i = 0; i < 10; i++) {
        final group = groups[i];
        final count = i < counts.length ? counts[i] : 0;
        expect(group.barRods.single.toY, count.toDouble());
        final tooltip = chart.data.barTouchData.touchTooltipData.getTooltipItem(
          group,
          i,
          group.barRods.single,
          0,
        );
        expect(tooltip!.text, '${votes == 0 ? '0.00' : '10.00'}% ($count人)');
      }
      final theme = Theme.of(tester.element(find.byType(BangumiRatingChart)));
      expect(groups[5].barRods.single.color, theme.colorScheme.tertiary);
      expect(groups[4].barRods.single.color, theme.disabledColor);
      expect(find.text('6★'), findsOneWidget);
    });
  }
}

BangumiInterest _interest(int rate) => BangumiInterest.mergeLocalSubmission(
  rate: rate,
  comment: 'Example review',
  tags: ['Example'],
);

BangumiItem _item({double average = 8.2}) => BangumiItem(
  id: 1,
  type: 2,
  name: 'Example',
  nameCn: '',
  summary: '',
  airDate: '',
  airWeekday: 1,
  rank: 0,
  images: const {'large': ''},
  tags: [],
  alias: [],
  ratingScore: average,
  votes: 100,
  votesCount: List.filled(10, 10),
  info: '',
);

Future<void> _showCollection(
  WidgetTester tester,
  BangumiItem item, {
  required CollectLayout layout,
  bool showRating = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: CollectLibraryView(
          entries: [
            CollectedBangumi(item, DateTime(2026), CollectType.watching.value),
          ],
          showRating: showRating,
          onOpen: (_) {},
          onChangeType: (_, _) {},
          canEdit: (_) => false,
          layout: layout,
          onLayoutChanged: (_) {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
