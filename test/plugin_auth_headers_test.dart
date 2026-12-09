import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/plugin/plugin_auth_store.dart';
import 'package:kazumi/services/plugin/rule_engine.dart';
import 'package:kazumi/webview/video/webview_auth_helper.dart';

void main() {
  setUp(() => PluginAuthStore.instance.resetForTest());

  test('local store keeps credentials out of Plugin.toJson', () async {
    await PluginAuthStore.instance.saveHeaders('DemoSite', {
      'authorization': 'Bearer old',
      'Authorization': 'Bearer secret-token',
      'Cookie': 'sid=1',
      'X-Empty': '   ',
    });
    final plugin = Plugin.fromJson({
      'api': '8',
      'name': 'DemoSite',
      'version': '1.0',
      'baseURL': 'https://anime.example.com',
    });
    expect(plugin.customHeaders, {
      'Authorization': 'Bearer secret-token',
      'Cookie': 'sid=1',
    });
    expect(plugin.toJson().toString(), isNot(contains('secret-token')));
    await PluginAuthStore.instance.clearHeaders('DemoSite');
    expect(plugin.customHeaders, isEmpty);
  });

  test('headersForUrl and buildHttpHeaders scope auth to same-site', () async {
    await PluginAuthStore.instance.saveHeaders('DemoSite', {
      'Authorization': 'Bearer secret-token',
      'Cookie': 'sid=abc',
      'X-Custom': 'keep-me',
      'Referer': 'https://custom-ref.example.com/',
    });
    final plugin = Plugin.fromJson({
      'api': '8',
      'name': 'DemoSite',
      'version': '1.0',
      'baseURL': 'https://anime.example.com/',
      'referer': 'https://explicit.example.com/',
    });
    final same = plugin.buildHttpHeaders(
      targetUrl: 'https://anime.example.com/hls/ep1.m3u8',
    );
    expect(same['authorization'], 'Bearer secret-token');
    expect(same['cookie'], 'sid=abc');
    expect(same['x-custom'], 'keep-me');
    expect(same['referer'], 'https://explicit.example.com/');

    expect(plugin.headersForUrl('https://cdn.other-host.net/video/ep1.m3u8'), {
      'X-Custom': 'keep-me',
      'Referer': 'https://custom-ref.example.com/',
    });
    expect(plugin.buildHttpHeaders().containsKey('authorization'), isFalse);
  });

  test('isSameSite handles multi-part TLDs, ports, IPs, and casing', () {
    const cases = [
      (
        'https://API.Example.COM.CN:443/v1',
        'https://anime.example.com.cn/',
        true,
      ),
      ('https://other.com.cn/v1', 'https://anime.example.com.cn/', false),
      (
        'https://evil-example.com.cn/v1',
        'https://anime.example.com.cn/',
        false,
      ),
      (
        'https://api.example.com.cn:8443/v1',
        'https://anime.example.com.cn/',
        false,
      ),
      ('http://127.0.0.1:8080/a', 'http://127.0.0.1:8080/b', true),
      ('http://127.0.0.2:8080/a', 'http://127.0.0.1:8080/b', false),
    ];
    for (final (a, b, expected) in cases) {
      expect(PluginAuthStore.isSameSite(a, b), expected, reason: '$a vs $b');
    }
  });

  test('cookie parsing and WebView auth script align with Dart rules', () {
    expect(PluginAuthStore.parseCookies(' a=1== ; bad ; b=2 '), {
      'a': '1==',
      'b': '2',
    });
    expect(
      buildAuthInjectionScript({}, pageUrl: 'https://a.example.com/'),
      isEmpty,
    );

    final multiPart = buildAuthInjectionScript({
      'Authorization': 'Bearer tok',
    }, pageUrl: 'https://anime.example.com.cn/watch/1');
    expect(multiPart, contains('site = "example.com.cn"'));
    expect(multiPart, contains('port = "443"'));
    expect(multiPart, contains("h.endsWith('.' + site)"));
    expect(multiPart, isNot(contains('site = "com.cn"')));

    final ipScript = buildAuthInjectionScript({
      'Authorization': 'Bearer tok',
    }, pageUrl: 'http://127.0.0.1:8080/watch/1');
    expect(ipScript, contains('host = "127.0.0.1"'));
    expect(ipScript, contains('site = ""'));
    expect(ipScript, contains('port = "8080"'));
  });

  test('mergeRuleHeaders merges cookies and strips third-party auth', () {
    final same = mergeRuleHeaders(
      baseUrl: 'https://next.xifanacg.com/',
      targetUrl: 'https://api.xifanacg.com/rest/v1/rpc/search_animes',
      pluginHeaders: {
        'Authorization': 'Bearer plugin-token',
        'Cookie': 'sid=login; shared=old',
      },
      cookieHeader: 'cf=ok; shared=captcha',
      requestHeaders: {'Authorization': '  ', 'Cookie': 'api=1'},
    );
    expect(same['authorization'], 'Bearer plugin-token');
    expect(same['cookie'], 'sid=login; shared=captcha; cf=ok; api=1');

    final cross = mergeRuleHeaders(
      baseUrl: 'https://next.xifanacg.com/',
      targetUrl: 'https://other.net/api/search',
      pluginHeaders: {'Authorization': 'Bearer plugin-token', 'X-App': '1'},
    );
    expect(cross.containsKey('authorization'), isFalse);
    expect(cross['x-app'], '1');
  });
}
