import 'package:kazumi/modules/bangumi/bangumi_item.dart';

String? collectRatingLabel(BangumiItem item) {
  final personal = item.personalRating;
  if (personal != null) return '我的评分 $personal 分';
  if (item.ratingScore > 0) {
    return '平均分 ${item.ratingScore.toStringAsFixed(1)} 分';
  }
  return null;
}
