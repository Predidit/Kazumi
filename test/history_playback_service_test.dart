import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/player/history_playback_service.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';

class _Downloads extends Fake implements DownloadController {}

class _PendingPlugin extends Fake implements Plugin {
  @override
  String get name => 'fixture';

  @override
  String get baseUrl => 'https://new.test';

  @override
  String get chapterMode => 'xpath';

  final requested = <String>[];
  String? missing;
  final chapters = Completer<List<Road>>();

  @override
  Future<List<Road>> queryChapterRoads(
    String source, {
    RuleCancelToken? cancelToken,
  }) {
    requested.add(source);
    if (source == missing) return Future.value([]);
    return chapters.future;
  }
}

void main() {
  test('old absolute chapter links follow a rule domain change', () async {
    final plugin = _PendingPlugin();
    final plugins = PluginsController()..pluginList.add(plugin);
    final service = HistoryPlaybackService(plugins, _Downloads());
    final item = BangumiItem.fromJson({
      'id': 1,
      'name': 'Series',
      'rating': {},
      'images': {},
    });
    final history = History(
      item,
      1,
      plugin.name,
      DateTime(2026),
      'http://old.test/series/?s=2',
      'EP1',
      identityVersion: History.sourceIdentity,
      episodePageUrl: 'http://old.test/watch?id=1',
    );
    plugin.chapters.complete([
      Road(
        name: 'main',
        data: ['https://new.test/watch?id=1'],
        identifier: ['EP1'],
      ),
    ]);
    final original = await service.open(history) as HistoryPlaybackReady;
    expect(plugin.requested, [history.lastSrc]);
    expect((original.args as OnlineVideoPlaybackArgs).src, history.lastSrc);
    plugin.missing = history.lastSrc;
    plugin.requested.clear();
    final ready = await service.open(history) as HistoryPlaybackReady;
    expect(plugin.requested, [history.lastSrc, 'https://new.test/series/?s=2']);
    expect((ready.args as OnlineVideoPlaybackArgs).src, plugin.requested.last);
    history.lastSrc = 'https://other.test/series/?s=2';
    plugin.missing = history.lastSrc;
    plugin.requested.clear();
    await service.open(history);
    expect(plugin.requested, [history.lastSrc]);
  });

  test(
    'history card keeps the selected page while chapters are loading',
    () async {
      final plugin = _PendingPlugin();
      final plugins = PluginsController()..pluginList.add(plugin);
      final service = HistoryPlaybackService(plugins, _Downloads());
      final item = BangumiItem.fromJson({
        'id': 1,
        'name': 'Series',
        'rating': {},
        'images': {},
      });
      final history = History(
        item,
        1,
        plugin.name,
        DateTime(2026),
        '/season',
        'EP1',
        identityVersion: History.sourceIdentity,
        episodePageUrl: '/ep1',
      )..progresses['page:/ep1'] = Progress(1, 0, 600000);

      final opening = service.open(history);
      history
        ..episodePageUrl = '/ep2'
        ..lastWatchEpisode = 2
        ..progresses['page:/ep2'] = Progress(2, 1, 180000);
      plugin.chapters.complete([
        Road(name: 'main', data: ['/ep2', '/ep1'], identifier: ['EP2', 'EP1']),
      ]);

      final ready = await opening as HistoryPlaybackReady;
      final args = ready.args as OnlineVideoPlaybackArgs;
      final target = args.resumeFrom!;
      expect(target, (page: '/ep1', road: 0));
      expect(Road.locatePage(args.roads, target.page, target.road), (
        road: 0,
        episode: 2,
      ));
    },
  );
}
