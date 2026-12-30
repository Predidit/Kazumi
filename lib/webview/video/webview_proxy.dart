import 'package:flutter_inappwebview_android/flutter_inappwebview_android.dart'
    as android;
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/storage/storage.dart';

final _proxy = WebViewProxy((url) async {
  final supported = await android.AndroidWebViewFeature.instance()
      .isFeatureSupported(WebViewFeature.PROXY_OVERRIDE);
  if (!supported) {
    KazumiLogger().w('WebView: 当前 Android 版本不支持代理');
    return;
  }
  final controller = android.AndroidProxyController.instance();
  if (url == null) {
    await controller.clearProxyOverride();
  } else {
    await controller.setProxyOverride(
      settings: ProxySettings(proxyRules: [ProxyRule(url: url)]),
    );
  }
});

Future<void> setupWebViewProxy() {
  final enabled = GStorage.getSetting(SettingsKeys.proxyEnable);
  return _proxy.apply(
    enabled
        ? ProxyUtils.getFormattedProxyUrl(
            GStorage.getSetting(SettingsKeys.proxyUrl),
          )
        : null,
  );
}

/// Android shares one proxy override across WebViews. Serialize changes and
/// replace a live rule directly so other requests never see a temporary gap.
final class WebViewProxy {
  WebViewProxy(this._set);
  final Future<void> Function(String?) _set;
  Future<void> _tail = Future.value();
  String? _applied;

  Future<void> apply(String? url) => _tail = _tail.then((_) async {
    if (_applied == url) return;
    try {
      await _set(url);
      _applied = url;
    } catch (_) {
      KazumiLogger().w('WebView: 设置代理失败');
    }
  });
}
