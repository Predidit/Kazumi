import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/bangumi/bangumi_interest.dart';

String? collectRatingLabel(BangumiItem item, {BangumiInterest? interest}) {
  final personal = interest?.personalRating;
  if (personal != null) return '我的评分 $personal\u00a0分';
  if (item.ratingScore > 0) {
    return '平均分 ${item.ratingScore.toStringAsFixed(1)}\u00a0分';
  }
  return null;
}
