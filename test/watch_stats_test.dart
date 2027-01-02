import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/my/watch_stats.dart';

void main() {
  test(
    'counts each episode number once per Bangumi across history sources',
    () {
      History history(int id, String rule, String source,
          {bool offline = false, bool legacy = false}) {
        final item = BangumiItem.fromJson({
          'id': id, 'name': 'Series', 'rating': {}, 'images': {},
        });
        final row = History(
          item, 1, rule, DateTime.utc(2026), source, 'EP1',
          entryKind: offline ? HistoryEntryKind.offline : HistoryEntryKind.online,
          identityVersion: legacy ? History.legacyIdentity : History.sourceIdentity,
        );
        row.progresses[row.progressKey(1, '/$source/1')] = Progress(1, 0, 1000);
        return row;
      }

      final first = history(1, 'rule-a', 'season-a');
      first.progresses[first.progressKey(2, '/season-a/2')] = Progress(2, 0, 1000);
      final stats = WatchStats.from(
        histories: [
          first,
          history(1, 'rule-b', 'season-b'),
          history(1, 'rule-b', 'cache', offline: true),
          history(1, 'rule-a', 'season-a', legacy: true),
          history(2, 'rule-a', 'other'),
        ],
        downloadRecords: [],
      );
      expect(stats.watchedBangumiCount, 2);
      expect(stats.watchedEpisodeCount, 3);
    },
  );
}
