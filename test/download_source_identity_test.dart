import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/video/video_controller.dart';

void main() {
  test(
    'source titles do not identify downloads and playlist slots may overlap',
    () {
      final record = DownloadRecord(
        10639,
        'Subject',
        '',
        'rule',
        {},
        DateTime(2026),
        sourceId: 'series/A',
        sourceTitle: 'Season A',
      );
      final other = DownloadRecord(
        10639,
        'Subject',
        '',
        'rule',
        {},
        DateTime(2026),
        sourceId: 'series/B',
        sourceTitle: 'Season A',
      );

      DownloadEpisode add(String url, int road) {
        final id = record.availableEpisodeId(1);
        final episode = DownloadEpisode(
          1,
          'EP1',
          road,
          DownloadStatus.completed,
          1,
          1,
          1,
          '',
          '',
          '',
          null,
          '',
          0,
          url,
          storageId: id,
        );
        record.episodes[id] = episode;
        return episode;
      }

      final first = add('/season/a/ep1', 0);
      final alternate = add('/alternate/ep1', 1);
      expect(record.key, isNot(other.key));
      expect(first.id, isNot(alternate.id));
      expect(first.episodeNumber, alternate.episodeNumber);
      expect(
        first.relativeDirectory(record.key, 10639, 'rule'),
        isNot(alternate.relativeDirectory(record.key, 10639, 'rule')),
      );
      final snapshot = buildOfflineRoadListSnapshot(record.completedEpisodes);
      expect(snapshot.roads.map((r) => r.data.single), [
        first.id.toString(),
        alternate.id.toString(),
      ]);
      expect(
        snapshot.episodesById[alternate.id]?.episodePageUrl,
        '/alternate/ep1',
      );
    },
  );
}
