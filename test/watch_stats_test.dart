import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/my/watch_stats.dart';

void main() {
  test(
    'counts each episode number once per Bangumi across history sources',
    () {
      History history(
        int subject,
        String rule,
        String source, {
        bool offline = false,
        bool legacy = false,
      }) => History(
        BangumiItem.fromJson({
          'id': subject,
          'name': 'Series',
          'rating': {},
          'images': {},
        }),
        1,
        rule,
        DateTime.utc(2026),
        source,
        'EP1',
        entryKind: offline ? HistoryEntryKind.offline : HistoryEntryKind.online,
        identityVersion: legacy
            ? History.legacyIdentity
            : History.sourceIdentity,
      );

      final first = history(1, 'rule-a', 'season-a');
      final second = history(1, 'rule-b', 'season-b');
      final cached = history(1, 'rule-b', 'cache', offline: true);
      final legacy = history(1, 'rule-a', 'season-a', legacy: true);
      final other = history(2, 'rule-a', 'other');
      for (final row in [first, second, cached, legacy, other]) {
        row.progresses[row.progressKey(1, '/${row.lastSrc}/1')] = Progress(
          1,
          0,
          1000,
        );
      }
      first.progresses[first.progressKey(2, '/season-a/2')] = Progress(
        2,
        0,
        1000,
      );
      final stats = WatchStats.from(
        histories: [first, second, cached, legacy, other],
        downloadRecords: [],
      );
      expect(stats.watchedBangumiCount, 2);
      expect(stats.watchedEpisodeCount, 3);
    },
  );
}
