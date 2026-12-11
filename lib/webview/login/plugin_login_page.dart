import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart'
    as linux_webview;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/plugin/plugin_auth_store.dart';
import 'package:kazumi/utils/http_headers.dart';
import 'package:webview_windows/webview_windows.dart';

class PluginLoginPage extends StatefulWidget {
  const PluginLoginPage({
    super.key,
    required this.initialUrl,
    this.userAgent = '',
    this.title = 'WebView 登录',
  });

  final String initialUrl;
  final String userAgent;
  final String title;

  @override
  State<PluginLoginPage> createState() => _PluginLoginPageState();
}

class _PluginLoginPageState extends State<PluginLoginPage> {
  PlatformInAppWebViewController? _inAppController;
  PlatformInAppWebViewWidget? _inAppWidget;
  WebviewController? _winController;
  final List<StreamSubscription<dynamic>> _winSubs = [];
  linux_webview.Webview? _linuxWebview;

  late String _currentUrl = widget.initialUrl;
  String _capturedAuth = '';
  bool _completing = false;
  String get _ua =>
      widget.userAgent.trim().isEmpty ? getRandomUA() : widget.userAgent.trim();

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      _initWindows();
    } else if (Platform.isLinux) {
      _initLinux();
    } else {
      _initInApp();
    }
  }

  void _clearWinSubs() {
    for (final s in _winSubs) {
      s.cancel();
    }
    _winSubs.clear();
  }

  @override
  void dispose() {
    _clearWinSubs();
    _winController?.dispose();
    _linuxWebview?.close();
    super.dispose();
  }

  String _captureScript(String sendExpr) =>
      '''
(function() {
  if (window.__kazumiLoginHooked) return;
  window.__kazumiLoginHooked = true;
  function send(v) { var s = v ? String(v).trim() : ''; if (s) try { $sendExpr } catch (_) {} }
  function pick(h) {
    if (!h) return null;
    if (typeof Headers !== 'undefined' && h instanceof Headers) return h.get('authorization');
    if (Array.isArray(h)) { var p = h.find(function(x) { return x && String(x[0]).toLowerCase() === 'authorization'; }); return p && p[1]; }
    for (var k in h) if (k.toLowerCase() === 'authorization') return h[k];
  }
  var f = window.fetch;
  if (typeof f === 'function') window.fetch = function(i, n) {
    try { send(pick(n && n.headers) || (typeof Request !== 'undefined' && i instanceof Request && pick(i.headers))); } catch (_) {}
    return f.apply(this, arguments);
  };
  var s = XMLHttpRequest.prototype.setRequestHeader;
  XMLHttpRequest.prototype.setRequestHeader = function(k, v) {
    if (k && String(k).toLowerCase() === 'authorization') send(v);
    return s.apply(this, arguments);
  };
})();
''';

  void _onAuth(String raw) {
    final auth = raw.trim();
    if (auth.isNotEmpty && auth != _capturedAuth && mounted) {
      setState(() => _capturedAuth = auth);
    }
  }

  void _onWebMessage(dynamic message) {
    final s = '$message';
    if (s.startsWith('auth:')) _onAuth(s.substring(5));
  }

  void _fail(Object error) {
    if (!mounted) return;
    KazumiDialog.showToast(message: 'WebView 初始化失败：$error');
    Navigator.of(context).pop();
  }

  void _initInApp() {
    final script = _captureScript(
      "window.flutter_inappwebview.callHandler('AuthHeaderBridge', s);",
    );
    _inAppWidget = PlatformInAppWebViewWidget(
      PlatformInAppWebViewWidgetCreationParams(
        initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
        initialSettings: InAppWebViewSettings(
          userAgent: _ua,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          sharedCookiesEnabled: true,
          thirdPartyCookiesEnabled: true,
        ),
        initialUserScripts: UnmodifiableListView([
          UserScript(
            source: script,
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            forMainFrameOnly: false,
          ),
        ]),
        onWebViewCreated: (c) {
          _inAppController = c;
          c.addJavaScriptHandler(
            handlerName: 'AuthHeaderBridge',
            callback: (args) {
              if (args.isNotEmpty) _onAuth('${args.first}');
            },
          );
        },
        onLoadStart: (_, url) {
          if (url != null) _currentUrl = '$url';
        },
      ),
    );
  }

  Future<void> _initWindows() async {
    final c = WebviewController();
    try {
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      await c.setUserAgent(_ua);
      await c.setPopupWindowPolicy(WebviewPopupWindowPolicy.sameWindow);
      await c.addScriptToExecuteOnDocumentCreated(
        _captureScript("window.chrome.webview.postMessage('auth:' + s);"),
      );
      _winSubs.addAll([
        c.url.listen((u) {
          if (u.isNotEmpty) _currentUrl = u;
        }),
        c.webMessage.listen(_onWebMessage),
      ]);
      await c.loadUrl(widget.initialUrl);
      if (!mounted) {
        _clearWinSubs();
        await c.dispose();
        return;
      }
      setState(() => _winController = c);
    } catch (e) {
      _clearWinSubs();
      unawaited(c.dispose().catchError((_) {}));
      _fail(e);
    }
  }

  Future<void> _initLinux() async {
    try {
      final w = await linux_webview.WebviewWindow.create(
        configuration: linux_webview.CreateConfiguration(
          headless: false,
          title: widget.title,
          userScripts: [
            linux_webview.UserScript(
              source: _captureScript(
                "window.webkit.messageHandlers.msgToNative.postMessage('auth:' + s);",
              ),
              injectionTime:
                  linux_webview.UserScriptInjectionTime.documentStart,
            ),
          ],
        ),
      );
      if (!mounted) return w.close();
      _linuxWebview = w;
      w.setOnUrlRequestCallback((u) {
        if (u.isNotEmpty) _currentUrl = u;
        return true;
      });
      w.addOnWebMessageReceivedCallback(_onWebMessage);
      w.onClose.whenComplete(() {
        _linuxWebview = null;
        if (mounted) setState(() {});
      });
      w.launch(widget.initialUrl);
      setState(() {});
    } catch (e) {
      _fail(e);
    }
  }

  Future<void> _completeAndReturn() async {
    if (_completing) return;
    _completing = true;
    final cookie = await _collectCookies();
    _linuxWebview?.close();
    _linuxWebview = null;
    if (!mounted) return;
    Navigator.of(context).pop(<String, String>{
      if (_capturedAuth.isNotEmpty) 'Authorization': _capturedAuth,
      if (cookie.isNotEmpty) 'Cookie': cookie,
    });
  }

  Future<String> _collectCookies() async {
    final merged = <String, String>{};
    final urls = {widget.initialUrl, _currentUrl}.where((u) => u.isNotEmpty);
    try {
      if (Platform.isWindows) {
        for (final url in urls) {
          merged.addAll(
            PluginAuthStore.parseCookies(await _winController?.getCookies(url)),
          );
        }
      } else if (Platform.isLinux) {
        final hosts = urls
            .map((u) => Uri.tryParse(u)?.host.toLowerCase() ?? '')
            .where((h) => h.isNotEmpty)
            .toSet();
        for (final c in await _linuxWebview?.getAllCookies() ?? const []) {
          final d = c.domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
          if (c.name.isNotEmpty &&
              hosts.any((h) => h == d || h.endsWith('.$d'))) {
            merged[c.name] = c.value;
          }
        }
      } else {
        final manager = PlatformCookieManager(
          PlatformCookieManagerCreationParams(),
        );
        for (final url in urls) {
          for (final c in await manager.getCookies(url: WebUri(url))) {
            if (c.name.isNotEmpty) merged[c.name] = '${c.value ?? ''}';
          }
        }
      }
    } catch (_) {}
    return PluginAuthStore.formatCookies(merged);
  }

  Widget _buildBody(BuildContext context) {
    if (Platform.isWindows) {
      return _winController != null
          ? Webview(_winController!)
          : const Center(child: CircularProgressIndicator());
    }
    if (Platform.isLinux) {
      return Center(
        child: FilledButton.icon(
          onPressed: _completeAndReturn,
          icon: const Icon(Icons.check_rounded),
          label: Text(
            _linuxWebview != null
                ? '完成并获取'
                : (_capturedAuth.isNotEmpty ? '返回已捕获令牌' : '窗口已关闭，返回重试'),
          ),
        ),
      );
    }
    return _inAppWidget?.build(context) ??
        const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _capturedAuth.isNotEmpty ? '${widget.title}（已捕获）' : widget.title,
        style: const TextStyle(fontSize: 16),
      ),
      actions: [
        IconButton(
          tooltip: '刷新',
          onPressed: () => Platform.isWindows
              ? _winController?.reload()
              : Platform.isLinux
              ? _linuxWebview?.reload()
              : _inAppController?.reload(),
          icon: const Icon(Icons.refresh_rounded),
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton.icon(
            onPressed: _completeAndReturn,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('完成并获取'),
          ),
        ),
      ],
    ),
    body: _buildBody(context),
  );
}
