import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';

void main() {
  const base = 'https://example.org/';
  const timeout = VideoSourceTimeoutException(Duration(seconds: 15));
  const result = VideoSource(
    url: 'https://example.org/test.m3u8',
    offset: 65,
    type: VideoSourceType.online,
  );
  Road row(String path, [String title = '第01集']) =>
      Road(name: path, data: [path], identifier: [title]);
  late List<int> calls;
  late List<Road> roads;
  late bool active;

  setUp(() {
    calls = [];
    roads = [row('/1'), row('/2'), row('/3')];
    active = true;
  });

  Future<VideoSource> run(VideoSource Function(int) answer) =>
      resolveWithRoadFallback(
        roads: roads,
        baseUrl: base,
        road: 0,
        episode: 1,
        isActive: () => active,
        resolve: (r) async {
          calls.add(r);
          return answer(r);
        },
      );

  test('keeps a successful selection', () async {
    expect(await run((_) => result), same(result));
    expect(calls, [0]);
  });
  test('only the matching alternate is attempted after a timeout', () async {
    roads[1] = row('/2', '第02集');
    final source = await run((i) {
      if (i == 0) throw timeout;
      return result;
    });
    expect(calls, [0, 2]);
    expect(source.offset, 65);
  });
  test('never tries a third road', () async {
    await expectLater(
      run((_) => throw timeout),
      throwsA(isA<VideoSourceTimeoutException>()),
    );
    expect(calls, [0, 1]);
  });
  test('does not retry a cancellation or a parser error', () async {
    for (final issue in [
      const VideoSourceCancelledException(),
      StateError('parse'),
    ]) {
      calls.clear();
      await expectLater(run((_) => throw issue), throwsA(same(issue)));
      expect(calls, [0]);
    }
  });
  test('leaving or switching episodes stops a late retry', () async {
    await expectLater(
      run((_) {
        active = false;
        throw timeout;
      }),
      throwsA(isA<VideoSourceCancelledException>()),
    );
    expect(calls, [0]);
  });
  test('ignores repeated links, invalid rows and mismatched titles', () {
    final bad = [
      row('/1/'),
      row('https://example.org/1'),
      row('/3', '第02集'),
      row(''),
      row('/4', ''),
      row('file:///tmp/video'),
      Road(name: 'missing', data: [], identifier: []),
      Road(name: 'dup', data: ['/a', '/b'], identifier: ['第01集', '第01集']),
    ];
    expect(
      alternateRoad([row('/1'), ...bad], baseUrl: base, road: 0, episode: 1),
      isNull,
    );
    expect(alternateRoad(roads, baseUrl: base, road: 0, episode: 5), isNull);
    expect(alternateRoad(roads, baseUrl: base, road: 2, episode: 1), 0);
  });
  test('the only original road keeps its timeout', () async {
    roads = [row('/1')];
    await expectLater(run((_) => throw timeout), throwsA(same(timeout)));
    expect(calls, [0]);
  });
}
