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
    final remote = BangumiCollection.fromJson({
      'subject_id': 1,
      'type': 2,
      'rate': 6,
      'updated_at': '2026-12-09T00:00:00Z',
      'subject': {'id': 1, 'name': 'Example', 'score': 8.2},
    }).toBangumiItem();
    expect(remote.personalRating, 6);
    expect(remote.ratingScore, 8.2);
    expect(collectRatingLabel(remote), '我的评分 6 分');
  });

  test('ratings and clearing survive closing and reopening Hive', () async {
    final directory = await Directory.systemTemp.createTemp('kazumi_rating_');
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(BangumiItemAdapter());
    }
    try {
      var box = await Hive.openBox<BangumiItem>('ratings');
      final item = _item(rate: 6);
      await box.put(1, item);
      await box.close();
      box = await Hive.openBox<BangumiItem>('ratings');
      final restored = box.get(1)!;
      expect(restored.personalRating, 6);
      expect(restored.ratingScore, 8.2);
      expect(restored.interest!.comment, 'Example review');
      restored.interest = BangumiInterest.mergeLocalSubmission(
        previous: restored.interest,
        rate: 0,
        comment: '',
        tags: [],
      );
      await box.put(1, restored);
      await box.close();
      box = await Hive.openBox<BangumiItem>('ratings');
      expect(box.get(1)!.personalRating, isNull);
      expect(collectRatingLabel(box.get(1)!), '平均分 8.2 分');
      await box.close();
    } finally {
      await Hive.close();
      await directory.delete(recursive: true);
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

  test('legacy Hive entries load without a personal rating', () async {
    final directory = await Directory.systemTemp.createTemp('kazumi_legacy_');
    Hive.init(directory.path);
    Hive.registerAdapter<BangumiItem>(_LegacyItemAdapter(), override: true);
    try {
      var box = await Hive.openBox<BangumiItem>('legacy');
      await box.put(1, _item());
      await box.close();
      Hive.registerAdapter<BangumiItem>(BangumiItemAdapter(), override: true);
      box = await Hive.openBox<BangumiItem>('legacy');
      expect(box.get(1)!.personalRating, isNull);
      expect(collectRatingLabel(box.get(1)!), '平均分 8.2 分');
      await box.close();
    } finally {
      Hive.registerAdapter<BangumiItem>(BangumiItemAdapter(), override: true);
      await Hive.close();
      await directory.delete(recursive: true);
    }
  });

  testWidgets('chart highlights personal scores', (tester) async {
    final item = _item(rate: 6);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 500,
            child: BangumiRatingChart(bangumiItem: item),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final chart = tester.widget<BarChart>(find.byType(BarChart));
    final groups = chart.data.barGroups;
    expect(
      groups.map((group) => group.barRods.single.toY),
      item.votesCount.map((count) => count.toDouble()),
    );
    final context = tester.element(find.byType(BangumiRatingChart));
    expect(
      groups[5].barRods.single.color,
      Theme.of(context).colorScheme.tertiary,
    );
    expect(groups[4].barRods.single.color, Theme.of(context).disabledColor);
    expect(find.text('6★'), findsOneWidget);
    final tooltip = chart.data.barTouchData.touchTooltipData.getTooltipItem(
      groups[5],
      5,
      groups[5].barRods.single,
      0,
    );
    expect(tooltip!.text, '10.00% (10人)');
  });
}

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
