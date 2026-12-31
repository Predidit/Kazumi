import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';

/// 收藏元数据视为过期的默认时长。
const Duration bangumiInfoMaxAge = Duration(days: 7);

/// 判断已收藏番剧的元数据是否过期。
/// [lastRefreshedTime] 为 null（从未刷新）视为过期。
bool isBangumiInfoStale(
  DateTime? lastRefreshedTime,
  DateTime now, {
  Duration maxAge = bangumiInfoMaxAge,
}) {
  if (lastRefreshedTime == null) return true;
  return now.difference(lastRefreshedTime) > maxAge;
}

/// 静默刷新的结果，供调用页区分「无需刷新」「已刷新」「刷新失败」。
enum BangumiAutoRefreshOutcome { skipped, refreshed, failed }

/// 对已收藏且元数据过期的番剧静默刷新一次。
///
/// - 未收藏或未过期：不发请求，返回 [BangumiAutoRefreshOutcome.skipped]。
/// - 发起刷新成功：返回 [BangumiAutoRefreshOutcome.refreshed]。
/// - 发起刷新但拿不到数据：返回 [BangumiAutoRefreshOutcome.failed]。
///
/// 刷新会经 `updateCollectible` 写回收藏并记录 [CollectedBangumi.lastRefreshedTime]。
Future<BangumiAutoRefreshOutcome> autoRefreshCollectedBangumiInfoIfStale({
  required InfoController infoController,
  required CollectController collectController,
  DateTime? now,
}) async {
  final CollectedBangumi? collectible = collectController.getCollectible(
    infoController.bangumiItem.id,
  );
  if (collectible == null) {
    return BangumiAutoRefreshOutcome.skipped;
  }
  if (!isBangumiInfoStale(
    collectible.lastRefreshedTime,
    now ?? DateTime.now(),
  )) {
    return BangumiAutoRefreshOutcome.skipped;
  }
  final bool refreshed = await infoController.refreshBangumiInfoByID(
    infoController.bangumiItem.id,
  );
  return refreshed
      ? BangumiAutoRefreshOutcome.refreshed
      : BangumiAutoRefreshOutcome.failed;
}
