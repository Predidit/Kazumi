import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/roads/source_entry.dart';
import 'package:kazumi/utils/episode_url.dart';

void main() {
  test('同规则下独立站点与端口不串条目，原线路不能覆盖准确地址', () {
    const base = 'https://a.test';
    for (final url in ['$base/show?', '$base/show#', '$base/show?#']) {
      expect(ruleUrlAliases(base, url), contains(ruleRelativeUrl(base, url)));
    }
    String source(String url) =>
        SourceEntry.key(1, 'rule', ruleRelativeUrl(base, url));
    expect(ruleRelativeUrl(base, '$base/play/1?q=a#b'), '/play/1?q=a#b');
    expect(source('$base/show'), source('/show'));
    for (final host in ['https://b.test', '$base:8443']) {
      expect(source('$host/show'), isNot(source('$base/show')));
      final roads = [
        for (final site in [base, host])
          Road(name: site, data: ['$site/play/1'], identifier: ['1']),
      ];
      expect(Road.locatePage(roads, '$host/play/1', 0, baseUrl: base),
          (road: 1, episode: 1));
      expect(Road.locatePage(roads, '/play/1', 1, baseUrl: base),
          (road: 0, episode: 1));
    }
  });

  test('同线路有重复页面时只用仍匹配的原集号消除歧义', () {
    final roads = [
      Road(name: 'A', data: ['/a', '/a', '/b'], identifier: ['播放', '1', '2']),
    ];
    expect(Road.locatePage(roads, '/a', 0, preferredEpisode: 2),
        (road: 0, episode: 2));
    expect(Road.locatePage(roads, '/a', 0, preferredEpisode: 3), isNull);
    expect(Road.locatePage(roads, '/a', 1, preferredEpisode: 2), isNull);
  });

  test('搜索只在本站原页缺失时回退，换域或匹配有歧义时保留选集提示', () {
    const base = 'https://new.test';
    final roads = [
      Road(name: 'A', data: ['$base/1', '$base/1'], identifier: ['1', '2']),
    ];
    ({int road, int episode})? search(String page) =>
        Road.locatePage(roads, page, 0,
            baseUrl: base, preferredEpisode: 8, fallbackToFirst: true);
    expect(Road.locatePage(roads, '/8', 0, baseUrl: base), isNull);
    expect(search('/8'), (road: 0, episode: 1));
    expect(search('http://new.test/8'), (road: 0, episode: 1));
    expect(search('http://old.test/8'), isNull);
    expect(search('//old.test/8'), isNull);
    expect(search('$base:8443/8'), isNull);
    expect(search('/1'), isNull);
  });

  test('章节回退只在原站请求地址改变时重试', () {
    const base = 'https://new.test';
    const page = 'http://new.test/play/1';
    String? retry(String source) => chapterSourceFallback(source, page, base);
    expect(retry('http://new.test/show'), isNull);
    expect(retry('//new.test/show'), isNull);
    expect(retry('https://other.test/show'), isNull);
    expect(retry('https://new.test:8443/show'), isNull);
    expect(
      chapterSourceFallback(
        'http://old.test/show/?s=2#ep', 'http://old.test/1', base,
      ),
      '$base/show/?s=2#ep',
    );
  });

  group('normalizeEpisodeUrl', () {
    const baseUrl = 'https://www.example.com';

    test('相对路径 + baseUrl → 绝对 URL', () {
      expect(
        normalizeEpisodeUrl(baseUrl, '/play/123.html'),
        'https://www.example.com/play/123.html',
      );
    });

    test('相对路径（无前导斜杠）基于 baseUrl 补全', () {
      expect(
        normalizeEpisodeUrl('https://www.example.com/', 'play/123.html'),
        'https://www.example.com/play/123.html',
      );
    });

    test('绝对路径原样（幂等）', () {
      const absolute = 'https://www.example.com/play/123.html';
      expect(normalizeEpisodeUrl(baseUrl, absolute), absolute);
    });

    test('http 与 https 同站归一到同一 key（协议以 baseUrl 为准）', () {
      final viaHttp =
          normalizeEpisodeUrl(baseUrl, 'http://www.example.com/play/123.html');
      final viaHttps =
          normalizeEpisodeUrl(baseUrl, 'https://www.example.com/play/123.html');
      expect(viaHttp, viaHttps);
      expect(viaHttp, 'https://www.example.com/play/123.html');
    });

    test('http baseUrl 下相对路径保持 http', () {
      expect(
        normalizeEpisodeUrl('http://www.example.com', '/play/123.html'),
        'http://www.example.com/play/123.html',
      );
    });

    test('http baseUrl 下同站绝对 URL 保持 http', () {
      expect(
        normalizeEpisodeUrl(
            'http://www.example.com', 'http://www.example.com/play/123.html'),
        'http://www.example.com/play/123.html',
      );
    });

    test('http baseUrl 下同站 https URL 归一到 http（同一 key）', () {
      expect(
        normalizeEpisodeUrl(
            'http://www.example.com', 'https://www.example.com/play/123.html'),
        'http://www.example.com/play/123.html',
      );
    });

    test('跨站 URL 保持原协议不改写', () {
      expect(
        normalizeEpisodeUrl(baseUrl, 'http://cdn.other.com/play/123'),
        'http://cdn.other.com/play/123',
      );
    });

    test('同 host 不同显式端口不改写协议', () {
      expect(
        normalizeEpisodeUrl(baseUrl, 'http://www.example.com:8080/play/123'),
        'http://www.example.com:8080/play/123',
      );
    });

    test('带端口的 http baseUrl 下相对路径保持 http 与端口', () {
      expect(
        normalizeEpisodeUrl('http://www.example.com:8080', '/play/123.html'),
        'http://www.example.com:8080/play/123.html',
      );
    });

    test('保留显式端口', () {
      expect(
        normalizeEpisodeUrl(baseUrl, 'https://www.example.com:8080/play/123'),
        'https://www.example.com:8080/play/123',
      );
    });

    test('protocol-relative URL 基于 baseUrl 补全协议', () {
      expect(
        normalizeEpisodeUrl(baseUrl, '//cdn.example.com/play/123'),
        'https://cdn.example.com/play/123',
      );
    });

    test('保留尾斜杠', () {
      expect(
        normalizeEpisodeUrl(baseUrl, '/play/123/'),
        'https://www.example.com/play/123/',
      );
      expect(
        normalizeEpisodeUrl(baseUrl, '/post/123/?p=2'),
        'https://www.example.com/post/123/?p=2',
      );
    });

    test('根路径尾斜杠保留', () {
      expect(
        normalizeEpisodeUrl(baseUrl, 'https://www.example.com/'),
        'https://www.example.com/',
      );
    });

    test('去除首尾空白', () {
      expect(
        normalizeEpisodeUrl(baseUrl, '  /play/123.html  '),
        'https://www.example.com/play/123.html',
      );
    });

    test('保留有意义的 query', () {
      expect(
        normalizeEpisodeUrl(baseUrl, '/play?id=123&ep=4'),
        'https://www.example.com/play?id=123&ep=4',
      );
    });

    test('空输入返回空串', () {
      expect(normalizeEpisodeUrl(baseUrl, ''), '');
      expect(normalizeEpisodeUrl(baseUrl, '   '), '');
    });

    test('baseUrl 缺失且为相对路径时原样返回去空白输入', () {
      expect(normalizeEpisodeUrl('', '/play/123.html'), '/play/123.html');
    });

    test('幂等性: normalize(normalize(x)) == normalize(x)', () {
      final cases = <String>[
        '/play/123.html',
        'play/123.html',
        'http://www.example.com/play/123/',
        'https://www.example.com/play/123.html',
        '  /play/123/  ',
        '/play?id=123&ep=4',
        'https://www.example.com/',
        '',
      ];
      for (final base in <String>[baseUrl, 'http://www.example.com']) {
        for (final raw in cases) {
          final once = normalizeEpisodeUrl(base, raw);
          final twice = normalizeEpisodeUrl(base, once);
          expect(twice, once,
              reason: 'not idempotent for: "$raw" (base: "$base")');
        }
      }
    });
  });
}
