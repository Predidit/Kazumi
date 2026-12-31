import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_type.dart';

part 'collect_module.g.dart';

@HiveType(typeId: 3)
class CollectedBangumi {
  @HiveField(0)
  BangumiItem bangumiItem;

  @HiveField(1)
  DateTime time;

  /// Refer to [CollectType]
  // 1. 在看
  // 2. 想看
  // 3. 搁置
  // 4. 看过
  // 5. 抛弃
  @HiveField(2)
  int type;

  /// 上次用最新 Bangumi 元数据刷新的时间（仅元数据刷新成功时写入）。
  /// 随收藏持久化，并会随 WebDAV 收藏同步跨设备（值同源，可接受）。
  /// 为 null 表示从未记录，视为过期。
  @HiveField(3)
  DateTime? lastRefreshedTime;

  String get key => bangumiItem.id.toString();

  CollectedBangumi(
    this.bangumiItem,
    this.time,
    this.type, {
    this.lastRefreshedTime,
  });

  static String getKey(BangumiItem bangumiItem) => bangumiItem.id.toString();

  @override
  String toString() {
    return 'type: $type, time: $time, anime: ${bangumiItem.name}';
  }
}
