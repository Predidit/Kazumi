import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/bangumi_info_refresh.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/repositories/collect_crud_repository.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

// Regression tests for Predidit/Kazumi#2825: 收藏详情页对过期元数据静默刷新。
void main() {
  late Directory directory;
  late PathProviderPlatform originalPathProvider;
  late _BangumiAdapter adapter;
  late CollectController collectController;
  late InfoController infoController;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_info_refresh_test_',
    );
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.collectibles.clear();
    await GStorage.putSetting(SettingsKeys.bangumiSyncEnable, false);
    DioFactory.reset();
    adapter = _BangumiAdapter();
    DioFactory.bangumiDio.httpClientAdapter.close();
    DioFactory.bangumiDio.httpClientAdapter = adapter;
    collectController = CollectController(CollectCrudRepository());
    infoController = InfoController(collectController);
  });

  tearDownAll(() async {
    DioFactory.bangumiDio.close(force: true);
    DioFactory.reset();
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    await directory.delete(recursive: true);
  });

  test('已收藏且过期：进详情自动刷新一次并写入 lastRefreshedTime', () async {
    // lastRefreshedTime 默认 null → 视为过期。
    await collectController.addCollect(
      _snapshot(ratingScore: 7.0, votes: 100, summary: '旧简介'),
      type: 1,
    );
    infoController.bangumiItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    adapter.respond = (options) async =>
        _json(_subjectJson(ratingScore: 8.5, votes: 999, summary: '最新简介'));

    final outcome = await autoRefreshCollectedBangumiInfoIfStale(
      infoController: infoController,
      collectController: collectController,
    );

    expect(outcome, BangumiAutoRefreshOutcome.refreshed);
    expect(adapter.requests, hasLength(1));
    expect(infoController.bangumiItem.ratingScore, 8.5);
    final collectible = collectController.getCollectible(2825)!;
    expect(collectible.bangumiItem.ratingScore, 8.5);
    expect(collectible.lastRefreshedTime, isNotNull);
    expect(
      DateTime.now().difference(collectible.lastRefreshedTime!).inMinutes,
      lessThan(1),
      reason: '刷新后应写入接近当前时间的 lastRefreshedTime',
    );
  });

  test('未过期或未收藏：不发起刷新请求', () async {
    // ① 已收藏但未过期（lastRefreshedTime=now）。
    await collectController.addCollect(
      _snapshot(ratingScore: 7.0, votes: 100, summary: '旧简介'),
      type: 1,
    );
    await _setLastRefreshed(DateTime.now());
    infoController.bangumiItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    adapter.requests.clear();

    var outcome = await autoRefreshCollectedBangumiInfoIfStale(
      infoController: infoController,
      collectController: collectController,
    );
    expect(outcome, BangumiAutoRefreshOutcome.skipped);
    expect(adapter.requests, isEmpty);

    // ② 未收藏。
    await GStorage.collectibles.clear();
    infoController.bangumiItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    adapter.requests.clear();

    outcome = await autoRefreshCollectedBangumiInfoIfStale(
      infoController: infoController,
      collectController: collectController,
    );
    expect(outcome, BangumiAutoRefreshOutcome.skipped);
    expect(adapter.requests, isEmpty);
  });

  test('过期自动刷新保留本地自定义 alias（检索关键词）', () async {
    // 收藏条目已带一个用户自定义检索关键词。
    final collectedItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    collectedItem.alias = ['自定义关键词'];
    await collectController.addCollect(collectedItem, type: 1);

    // 详情页从一个不含该关键词的快照进入（模拟从搜索页进入已收藏番剧）。
    infoController.bangumiItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    // 服务端返回的别名不含用户自定义关键词。
    adapter.respond = (options) async => _json(
      _subjectJson(
        ratingScore: 8.5,
        votes: 999,
        summary: '最新简介',
        alias: ['服务端别名'],
      ),
    );

    final outcome = await autoRefreshCollectedBangumiInfoIfStale(
      infoController: infoController,
      collectController: collectController,
    );

    expect(outcome, BangumiAutoRefreshOutcome.refreshed);
    final collectible = collectController.getCollectible(2825)!;
    // 元数据已刷新。
    expect(collectible.bangumiItem.ratingScore, 8.5);
    expect(collectible.bangumiItem.summary, '最新简介');
    // 本地自定义关键词保留，服务端别名不覆盖、也不复活已删别名。
    expect(collectible.bangumiItem.alias, contains('自定义关键词'));
    expect(collectible.bangumiItem.alias, isNot(contains('服务端别名')));
  });

  test('已收藏但本地别名为空时采用服务端别名', () async {
    // 模拟 Bangumi 导入的条目：本地 alias 为空。
    await collectController.addCollect(
      _snapshot(ratingScore: 7.0, votes: 100, summary: '旧简介'),
      type: 1,
    );
    infoController.bangumiItem = _snapshot(
      ratingScore: 7.0,
      votes: 100,
      summary: '旧简介',
    );
    adapter.respond = (options) async => _json(_subjectJson(
          ratingScore: 8.5,
          votes: 999,
          summary: '最新简介',
          alias: ['服务端别名'],
        ));

    final outcome = await autoRefreshCollectedBangumiInfoIfStale(
      infoController: infoController,
      collectController: collectController,
    );

    expect(outcome, BangumiAutoRefreshOutcome.refreshed);
    final collectible = collectController.getCollectible(2825)!;
    // 本地别名为空时，应填入服务端别名，否则导入条目永远没有别名。
    expect(collectible.bangumiItem.alias, contains('服务端别名'));
  });

  test('isBangumiInfoStale: 未来时间戳视为过期', () {
    final now = DateTime(2026, 12, 31, 12);
    // 未来时间（时钟偏差）应判为过期，触发一次纠正性刷新。
    expect(isBangumiInfoStale(now.add(const Duration(days: 3)), now), isTrue);
    // 未过期。
    expect(
      isBangumiInfoStale(now.subtract(const Duration(days: 1)), now),
      isFalse,
    );
    // 恰好等于上限不算过期，超过则过期。
    expect(isBangumiInfoStale(now.subtract(bangumiInfoMaxAge), now), isFalse);
    expect(
      isBangumiInfoStale(now.subtract(const Duration(days: 8)), now),
      isTrue,
    );
  });

  test('别名/关键词编辑（默认 markRefreshed:false）不重置 lastRefreshedTime', () async {
    await collectController.addCollect(
      _snapshot(ratingScore: 7.0, votes: 100, summary: '旧简介'),
      type: 1,
    );
    final fixed = DateTime(2026, 12, 28, 10, 30, 15);
    await _setLastRefreshed(fixed);
    final before = collectController.getCollectible(2825)!.lastRefreshedTime!;

    // 模拟 source_sheet 的别名/关键词编辑：默认 updateLocalCollect(markRefreshed:false)。
    await collectController.updateLocalCollect(
      _snapshot(
        ratingScore: 7.0,
        votes: 100,
        summary: '改过别名的简介',
        name: 'New Alias',
      ),
    );

    final after = collectController.getCollectible(2825)!;
    expect(after.bangumiItem.name, 'New Alias');
    expect(after.lastRefreshedTime, isNotNull);
    expect(after.lastRefreshedTime!.isAtSameMomentAs(before), isTrue);
  });
}

Future<void> _setLastRefreshed(DateTime time) async {
  final collectible = CollectCrudRepository().getCollectible(2825)!;
  collectible.lastRefreshedTime = time;
  await GStorage.putCollectible(collectible);
}

Map<String, dynamic> _subjectJson({
  required double ratingScore,
  required int votes,
  required String summary,
  String name = 'Example',
  String nameCn = '示例番剧',
  List<String> alias = const [],
}) => {
  'id': 2825,
  'type': 2,
  'name': name,
  'name_cn': nameCn,
  'summary': summary,
  'date': '2020-01-01',
  'images': {'large': 'https://example.com/cover.jpg'},
  'tags': [
    {'name': '标签A', 'count': 10},
  ],
  if (alias.isNotEmpty)
    'infobox': [
      {
        'key': '别名',
        'values': [
          for (final value in alias) {'v': value},
        ],
      },
    ],
  'rating': {
    'score': ratingScore,
    'total': votes,
    'rank': 500,
    'count': {for (var i = 1; i <= 10; i++) '$i': i},
  },
};

BangumiItem _snapshot({
  required double ratingScore,
  required int votes,
  required String summary,
  String name = 'Example',
  String nameCn = '示例番剧',
}) => BangumiItem.fromJson(
  _subjectJson(
    ratingScore: ratingScore,
    votes: votes,
    summary: summary,
    name: name,
    nameCn: nameCn,
  ),
);

ResponseBody _json(Object data, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _BangumiAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  Future<ResponseBody> Function(RequestOptions) respond = (_) async =>
      _json(<String, dynamic>{});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);
  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}
