import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/card/bangumi_rating_chart.dart';
import 'package:kazumi/modules/bangumi/bangumi_collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/sync_priority.dart';
import 'package:kazumi/modules/collect/collect_change_module.dart';
import 'package:kazumi/modules/collect/collect_layout.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_rating.dart';
import 'package:kazumi/modules/collect/collect_sync_merger.dart';
import 'package:kazumi/modules/collect/collect_type.dart';
import 'package:kazumi/pages/collect/collect_library_view.dart';

void main() {
  test('personal rating takes priority even without a community rating', () {
    final item = _item(rate: 6, average: 0);
    expect(collectRatingLabel(item), '我的评分 6 分');
    expect(item.ratingScore, 0);
  });

  test('invalid or missing personal ratings fall back to the average', () {
    for (final rate in [null, 0, -1, 11]) {
      expect(collectRatingLabel(_item(rate: rate)), '平均分 8.2 分');
      expect(collectRatingLabel(_item(rate: rate, average: 0)), isNull);
    }
  });

  test('remote collections keep personal and community ratings', () {
    final remote = _remoteReview({'type': 2}).toBangumiItem();
    expect(remote.personalRating, 6);
    expect(remote.ratingScore, 8.2);
    expect(collectRatingLabel(remote), '我的评分 6 分');
  });

  group('Hive persistence', () {
    late Directory directory;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('kazumi_rating_');
      Hive.init(directory.path);
      Hive.registerAdapter(BangumiItemAdapter(), override: true);
    });
    tearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    test('ratings and clearing survive reopening', () async {
      var box = await Hive.openBox<BangumiItem>('ratings');
      for (final rate in [6, 0]) {
        final item = box.get(1) ?? _item();
        item.interest = _interest(rate);
        await box.put(1, item);
        await box.close();
        box = await Hive.openBox<BangumiItem>('ratings');
        final restored = box.get(1)!;
        expect(restored.personalRating, rate == 0 ? isNull : rate);
        expect(restored.ratingScore, 8.2);
        expect(restored.interest!.comment, 'Example review');
        expect(
          collectRatingLabel(restored),
          rate == 0 ? '平均分 8.2 分' : '我的评分 6 分',
        );
      }
    });

    test('legacy entries load without a personal rating', () async {
      Hive.registerAdapter<BangumiItem>(_LegacyItemAdapter(), override: true);
      var box = await Hive.openBox<BangumiItem>('legacy');
      await box.put(1, _item());
      await box.close();
      Hive.registerAdapter<BangumiItem>(BangumiItemAdapter(), override: true);
      box = await Hive.openBox<BangumiItem>('legacy');
      expect(box.get(1)!.personalRating, isNull);
      expect(collectRatingLabel(box.get(1)!), '平均分 8.2 分');
    });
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
          item.interest = _interest(rate);
          await _showCollection(tester, item, layout: layout);
          expect(tester.takeException(), isNull);
          expect(find.text(collectRatingLabel(item)!), findsOneWidget);
          if (rate > 0) expect(find.textContaining('8.2'), findsNothing);
        }
        await _showCollection(tester, item, layout: layout, showRating: false);
        expect(find.textContaining('平均分'), findsNothing);
        expect(find.textContaining('我的评分'), findsNothing);
      });
    }
  }

  for (final (votes, counts) in [
    (100, List.filled(10, 10)),
    (0, <int>[]),
    (0, [3, 2]),
    (0, List.filled(10, 0)),
  ]) {
    testWidgets('chart: $votes votes, counts $counts', (tester) async {
      final item = _item(rate: 6)..votes = votes;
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

  for (final change in [
    {'comment': 'Changed review'},
    {
      'tags': ['Changed tag'],
    },
    {'rate': 9},
    {'rate': 0, 'comment': '', 'tags': <String>[]},
    {'ep_status': 3},
  ]) {
    test('sync detects interest changes: $change', () {
      final local = CollectedBangumi(_item(rate: 6), DateTime(2026), 1);
      final plan = _reviewPlan(local, change);
      expect(plan.totalOperations, 1);
      final mutation = plan.conflictLocalUpdates.single;
      final interest = _remoteReview(change).interest!;
      expect(mutation.changeAction, 2);
      expect(mutation.collectible.type, local.type);
      expect(mutation.collectible.time, local.time);
      expect(mutation.interest!.toJson(), interest.toJson());
      expect(mutation.collectible.bangumiItem.votesCount, hasLength(10));
      expect(local.bangumiItem.interest!.comment, 'Example review');
      expect(local.bangumiItem.personalRating, 6);
    });
  }

  test('unchanged review content does not create another update', () {
    final local = CollectedBangumi(_item(rate: 6), DateTime(2026), 1);
    final plan = _reviewPlan(local, {});
    expect(plan.totalOperations, 0);
  });

  for (final priority in BangumiSyncPriority.values) {
    test('review and status changes are planned once: ${priority.name}', () {
      final local = CollectedBangumi(_item(rate: 6), DateTime(2026), 1);
      final plan = _reviewPlan(local, {
        'rate': 9,
        'type': 2,
      }, priority: priority);
      final mutation = plan.conflictLocalUpdates.single;
      expect(mutation.changeAction, 2);
      expect(
        (mutation.interest ?? mutation.collectible.bangumiItem.interest)!.rate,
        9,
      );
      expect(
        mutation.collectible.type,
        priority == BangumiSyncPriority.localFirst ? 1 : 4,
      );
      expect(
        plan.conflictUploads,
        priority == BangumiSyncPriority.localFirst ? hasLength(1) : isEmpty,
      );
    });
  }

  test('review updates propagate to WebDAV with the same status', () {
    final local = CollectedBangumi(_item(rate: 6), DateTime(2026), 1);
    final remote = CollectedBangumi(_item(rate: 6), DateTime(2026), 1);
    final plan = _reviewPlan(local, {'comment': 'Changed review'});
    final mutation = plan.conflictLocalUpdates.single;
    mutation.collectible.bangumiItem.interest = mutation.interest;
    final result = CollectSyncMerger.mergeWebDav(
      localCollectibles: [mutation.collectible],
      localChanges: [CollectedBangumiChange(1, 1, mutation.changeAction, 1, 1)],
      remoteCollectibles: [remote],
      remoteChanges: [],
    );
    expect(result.collectibles.single.type, 1);
    expect(
      result.collectibles.single.bangumiItem.interest!.comment,
      'Changed review',
    );
    expect(result.changes, hasLength(1));
  });
}

BangumiCollectiblesMergePlan _reviewPlan(
  CollectedBangumi local,
  Map<String, dynamic> changes, {
  BangumiSyncPriority priority = BangumiSyncPriority.localFirst,
}) => CollectSyncMerger.planBangumi(
  localCollectibles: [local],
  remoteCollections: [_remoteReview(changes)],
  priority: priority,
);

BangumiCollection _remoteReview(Map<String, dynamic> changes) =>
    BangumiCollection.fromJson({
      'subject_id': 1,
      'type': 3,
      'rate': 6,
      'comment': 'Example review',
      'tags': ['Example'],
      'updated_at': '2026-12-10T00:00:00Z',
      'subject': {'id': 1, 'name': 'Example', 'score': 8.2},
      ...changes,
    });

class _LegacyItemAdapter extends BangumiItemAdapter {
  @override
  void write(BinaryWriter writer, BangumiItem item) {
    final fields = [
      item.id,
      item.type,
      item.name,
      item.nameCn,
      item.summary,
      item.airDate,
      item.airWeekday,
      item.rank,
      item.images,
      item.tags,
      item.alias,
      item.ratingScore,
      item.votes,
      item.votesCount,
      item.info,
    ];
    writer.writeByte(fields.length);
    for (var i = 0; i < fields.length; i++) {
      writer.writeByte(i);
      writer.write(fields[i]);
    }
  }
}

BangumiInterest _interest(int rate) => BangumiInterest.mergeLocalSubmission(
  rate: rate,
  comment: 'Example review',
  tags: ['Example'],
);

BangumiItem _item({int? rate, double average = 8.2}) => BangumiItem(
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
  interest: rate == null ? null : _interest(rate),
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
