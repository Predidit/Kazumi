import 'dart:convert';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:kazumi/services/plugin/plugin_auth_store.dart';

Future<URLRequest> buildAuthedUrlRequest(
  PlatformInAppWebViewController? controller,
  String url,
  Map<String, String> headers, {
  bool injectUserScript = true,
}) async {
  if (injectUserScript) {
    await controller?.removeUserScriptsByGroupName(groupName: 'kazumi_auth');
    final script = buildAuthInjectionScript(headers, pageUrl: url);
    if (script.isNotEmpty) {
      await controller?.addUserScript(
        userScript: UserScript(
          groupName: 'kazumi_auth',
          source: script,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
      );
    }
  }
  final cookieHeader = PluginAuthStore.headerValue(headers, 'cookie');
  final uri = Uri.tryParse(url.trim());
  if (cookieHeader != null && uri != null && uri.host.isNotEmpty) {
    try {
      final manager = PlatformCookieManager(
        PlatformCookieManagerCreationParams(),
      );
      final webUri = WebUri('${uri.origin}/');
      for (final e in PluginAuthStore.parseCookies(cookieHeader).entries) {
        await manager.setCookie(
          url: webUri,
          name: e.key,
          value: e.value,
          path: '/',
        );
      }
    } catch (_) {}
  }
  final navHeaders = {
    for (final e in headers.entries)
      if (e.key.toLowerCase() != 'cookie' &&
          e.key.toLowerCase() != 'user-agent')
        e.key: e.value,
  };
  return URLRequest(
    url: WebUri(url),
    headers: navHeaders.isNotEmpty ? navHeaders : null,
  );
}

String buildAuthInjectionScript(
  Map<String, String> headers, {
  required String pageUrl,
}) {
  final auth = PluginAuthStore.headerValue(headers, 'authorization');
  final uri = Uri.tryParse(pageUrl.trim());
  final scheme = uri?.scheme.toLowerCase() ?? '';
  if (auth == null ||
      uri == null ||
      uri.host.isEmpty ||
      (scheme != 'http' && scheme != 'https')) {
    return '';
  }
  final host = uri.host.toLowerCase();
  final port = '${PluginAuthStore.effectivePort(uri)}';
  final site = PluginAuthStore.siteDomain(host);
  return '''
(function() {
  var auth = ${jsonEncode(auth)}, proto = ${jsonEncode('$scheme:')}, port = ${jsonEncode(port)}, host = ${jsonEncode(host)}, site = ${jsonEncode(site)};
  if (window.__kazumiAuthHooked) return;
  function portOf(u) { return u.port || (u.protocol === 'https:' ? '443' : u.protocol === 'http:' ? '80' : ''); }
  function matchHost(h) { h = h.toLowerCase(); return site ? (h === site || h.endsWith('.' + site)) : h === host; }
  function ok(u) { try { var r = new URL(String(u), location.href); return r.protocol === proto && portOf(r) === port && matchHost(r.hostname); } catch (_) { return false; } }
  if (!ok(location.href)) return;
  window.__kazumiAuthHooked = true;
  var f = window.fetch;
  if (typeof f === 'function') window.fetch = function(i, n) {
    try {
      var r = typeof Request !== 'undefined' && i instanceof Request;
      if (ok(r ? i.url : i)) {
        var o = Object.assign({}, n), h = new Headers(o.headers || (r ? i.headers : undefined));
        if (!h.has('Authorization')) h.set('Authorization', auth);
        return f.call(window, i, Object.assign(o, { headers: h }));
      }
    } catch (_) {}
    return f.apply(this, arguments);
  };
  var o = XMLHttpRequest.prototype.open, s = XMLHttpRequest.prototype.setRequestHeader, d = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(m, u) { this._kh = false; this._ku = u; return o.apply(this, arguments); };
  XMLHttpRequest.prototype.setRequestHeader = function(k) { if (k && String(k).toLowerCase() === 'authorization') this._kh = true; return s.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function() { if (!this._kh && ok(this._ku)) try { s.call(this, 'Authorization', auth); } catch (_) {} return d.apply(this, arguments); };
})();
''';
}
