import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/player/controller/player_models.dart';
import 'package:kazumi/pages/video/video_controller.dart';

void main() {
  group('EpisodeRef', () {
    test('online keeps list index for history and parses title for danmaku',
        () {
      final episode = EpisodeRef.online(
        listIndex: 1,
        roadIndex: 0,
        displayTitle: '第13话',
        pageUrl: '/episode/13',
      );

      expect(episode.historyEpisodeNumber, 1);
      expect(episode.danmakuEpisodeNumber, 13);
      expect(episode.sortNumber, 13);
      expect(episode.originalRoadIndex, 0);
      expect(episode.pageUrl, '/episode/13');
    });

    test('online falls back to list index when title has no episode number',
        () {
      final episode = EpisodeRef.online(
        listIndex: 2,
        roadIndex: 1,
        displayTitle: 'OVA',
        pageUrl: '/ova',
      );

      expect(episode.historyEpisodeNumber, 2);
      expect(episode.danmakuEpisodeNumber, 2);
      expect(episode.sortNumber, isNull);
      expect(episode.originalRoadIndex, 1);
    });

    test('offline uses downloaded episode number for history and danmaku', () {
      const episode = EpisodeRef.offline(
        listIndex: 1,
        roadIndex: 0,
        displayTitle: '第13话',
        pageUrl: '/episode/13',
        episodeNumber: 13,
        originalRoadIndex: 2,
      );

      expect(episode.historyEpisodeNumber, 13);
      expect(episode.danmakuEpisodeNumber, 13);
      expect(episode.sortNumber, 13);
      expect(episode.originalRoadIndex, 2);
      expect(episode.listIndex, 1);
      expect(episode.pageUrl, '/episode/13');
    });
  });

  test('PlaybackInitParams carries danmaku episode independently', () {
    const params = PlaybackInitParams(
      videoUrl: 'file:///tmp/video.mp4',
      offset: 0,
      isLocalPlayback: true,
      bangumiId: 1,
      pluginName: 'plugin',
      episode: 1,
      danmakuEpisodeNumber: 13,
      httpHeaders: {},
      adBlockerEnabled: false,
      episodeTitle: '第13话',
      referer: '',
      currentRoad: 0,
    );

    expect(params.episode, 1);
    expect(params.danmakuEpisodeNumber, 13);
  });

  group('OfflineRoadListSnapshot', () {
    test('source titles do not identify downloads and playlist slots may overlap',
        () {
      DownloadRecord season(String source) => DownloadRecord(
        10639, 'Subject', '', 'rule', {}, DateTime(2026),
        sourceId: source, sourceTitle: 'Season A',
      );
      final record = season('series/A');
      expect(record.key, isNot(season('series/B').key));

      DownloadEpisode add(String url, int road) {
        final id = record.availableEpisodeId(1);
        return record.episodes[id] = _episode(1, 'EP1', road, storageId: id)
          ..episodePageUrl = url;
      }

      final first = add('/season/a/ep1', 0);
      final alternate = add('/alternate/ep1', 1);
      expect(first.id, isNot(alternate.id));
      expect(first.episodeNumber, alternate.episodeNumber);
      expect(
        first.relativeDirectory(record.key, 10639, 'rule'),
        isNot(alternate.relativeDirectory(record.key, 10639, 'rule')),
      );
      final snapshot = buildOfflineRoadListSnapshot(record.completedEpisodes);
      expect(snapshot.roads.map((r) => r.data.single),
          [first.id.toString(), alternate.id.toString()]);
      expect(snapshot.episodesById[alternate.id]?.episodePageUrl, '/alternate/ep1');
    });

    test('groups downloaded episodes by original road', () {
      final snapshot = buildOfflineRoadListSnapshot([
        _episode(2, '第二话', 2),
        _episode(1, '第一话', 0),
        _episode(4, '第四话', 2),
        _episode(3, '第三话', 0),
      ]);

      expect(snapshot.roads.length, 2);
      expect(snapshot.roads[0].name, '播放列表1');
      expect(snapshot.roads[0].data, ['1', '3']);
      expect(snapshot.roads[0].identifier, ['第一话', '第三话']);
      expect(snapshot.roads[1].name, '播放列表3');
      expect(snapshot.roads[1].data, ['2', '4']);
      expect(snapshot.originalRoadToDisplayRoad, {0: 0, 2: 1});
    });
  });
}

DownloadEpisode _episode(int episodeNumber, String name, int road,
    {int? storageId}) {
  return DownloadEpisode(
    episodeNumber,
    name,
    road,
    DownloadStatus.completed,
    1.0,
    0,
    0,
    '',
    '',
    '',
    DateTime(2026),
    '',
    0,
    '/episode/$episodeNumber',
    storageId: storageId,
  );
}
