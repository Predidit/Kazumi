import 'dart:async';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart'
    as linux_webview;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview_android/flutter_inappwebview_android.dart'
    as android_webview;
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/storage/storage.dart';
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
  linux_webview.Webview? _linuxWebview;

  String? get _customUa {
    final ua = widget.userAgent.trim();
    return ua.isEmpty ? null : ua;
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) {
      unawaited(_initWindows());
    } else if (Platform.isLinux) {
      unawaited(_initLinux());
    } else {
      unawaited(_initInApp());
    }
  }

  @override
  void dispose() {
    _winController?.dispose();
    _linuxWebview?.close();
    super.dispose();
  }

  void _fail(Object error) {
    if (!mounted) return;
    KazumiDialog.showToast(message: 'WebView 初始化失败：$error');
    Navigator.of(context).pop();
  }

  void _close() {
    _linuxWebview?.close();
    _linuxWebview = null;
    if (mounted) Navigator.of(context).pop();
  }

  String? _configuredProxyUrl() {
    if (!GStorage.getSetting(SettingsKeys.proxyEnable)) return null;
    return ProxyUtils.getFormattedProxyUrl(
      GStorage.getSetting(SettingsKeys.proxyUrl),
    );
  }

  Future<void> _setupAndroidProxy() async {
    final proxy = _configuredProxyUrl();
    if (proxy == null) return;
    try {
      final supported = await android_webview.AndroidWebViewFeature.instance()
          .isFeatureSupported(WebViewFeature.PROXY_OVERRIDE);
      if (!supported) return;
      final controller = android_webview.AndroidProxyController.instance();
      await controller.clearProxyOverride();
      await controller.setProxyOverride(
        settings: ProxySettings(proxyRules: [ProxyRule(url: proxy)]),
      );
    } catch (e) {
      KazumiLogger().w('PluginLoginPage: 设置 Android 代理失败 $e');
    }
  }

  Future<void> _initInApp() async {
    if (Platform.isAndroid) {
      await _setupAndroidProxy();
      if (!mounted) return;
    }
    final widgetView = PlatformInAppWebViewWidget(
      PlatformInAppWebViewWidgetCreationParams(
        initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
        initialSettings: InAppWebViewSettings(
          userAgent: _customUa,
          javaScriptEnabled: true,
          domStorageEnabled: true,
          sharedCookiesEnabled: true,
          thirdPartyCookiesEnabled: true,
        ),
        onWebViewCreated: (c) => _inAppController = c,
      ),
    );
    if (mounted) setState(() => _inAppWidget = widgetView);
  }

  Future<void> _initWindows() async {
    final proxy = _configuredProxyUrl();
    if (proxy != null) {
      try {
        await WebviewController.initializeEnvironment(
          additionalArguments: '--proxy-server=$proxy',
        );
      } catch (e) {
        KazumiLogger().w('PluginLoginPage: 设置 Windows 代理失败 $e');
      }
    }
    final c = WebviewController();
    try {
      await c.initialize();
      if (!mounted) {
        await c.dispose();
        return;
      }
      if (_customUa != null) {
        await c.setUserAgent(_customUa!);
      }
      await c.setPopupWindowPolicy(WebviewPopupWindowPolicy.sameWindow);
      await c.loadUrl(widget.initialUrl);
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() => _winController = c);
    } catch (e) {
      unawaited(c.dispose().catchError((_) {}));
      _fail(e);
    }
  }

  Future<void> _initLinux() async {
    linux_webview.ProxyConfiguration? proxyConfig;
    if (GStorage.getSetting(SettingsKeys.proxyEnable)) {
      final parsed = ProxyUtils.parseProxyUrl(
        GStorage.getSetting(SettingsKeys.proxyUrl),
      );
      if (parsed != null) {
        proxyConfig = linux_webview.ProxyConfiguration(
          host: parsed.$1,
          port: parsed.$2,
        );
      }
    }
    try {
      final w = await linux_webview.WebviewWindow.create(
        configuration: linux_webview.CreateConfiguration(
          headless: false,
          title: widget.title,
          proxy: proxyConfig,
        ),
      );
      if (!mounted) {
        w.close();
        return;
      }
      _linuxWebview = w;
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

  Widget _buildBody(BuildContext context) {
    if (Platform.isWindows) {
      return _winController != null
          ? Webview(_winController!)
          : const Center(child: CircularProgressIndicator());
    }
    if (Platform.isLinux) {
      return Center(
        child: FilledButton.icon(
          onPressed: _close,
          icon: const Icon(Icons.check_rounded),
          label: Text(_linuxWebview != null ? '完成登录' : '窗口已关闭，返回'),
        ),
      );
    }
    return _inAppWidget?.build(context) ??
        const Center(child: CircularProgressIndicator());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.title, style: const TextStyle(fontSize: 16)),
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
            onPressed: _close,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const Text('完成'),
          ),
        ),
      ],
    ),
    body: _buildBody(context),
  );
}
