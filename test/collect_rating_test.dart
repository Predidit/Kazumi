import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_collection.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_rating.dart';

void main() {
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

  test('source-specific IDs do not affect persisted review equality', () {
    final detail = BangumiInterest.fromJson({
      ..._interest(8).toJson(),
      'id': 999,
    });
    final collection = BangumiInterest.fromJson({
      ..._interest(8).toJson(),
      'id': 123,
    });
    expect(detail.toJson(), collection.toJson());
    expect(detail.toJson().containsKey('id'), isFalse);
  });
}

BangumiInterest _interest(int rate) => BangumiInterest.mergeLocalSubmission(
  rate: rate,
  comment: 'Review',
  tags: ['Example'],
);
