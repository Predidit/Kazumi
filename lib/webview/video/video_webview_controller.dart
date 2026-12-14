import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:kazumi/webview/video/impl/video_webview_android_impl.dart';
import 'package:kazumi/webview/video/impl/video_webview_impl.dart';
import 'package:kazumi/webview/video/impl/video_webview_windows_impl.dart';
import 'package:kazumi/webview/video/impl/video_webview_linux_impl.dart';
import 'package:kazumi/webview/video/impl/video_webview_apple_impl.dart';
import 'package:kazumi/services/platform/webview_feature_service.dart';
import 'package:kazumi/services/video_source/video_source_format.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/utils/m3u8_parser.dart';
import 'package:kazumi/utils/media.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

typedef VideoParserEvent = ({
  String url,
  int offset,
  VideoSourceFormat format,
});

abstract class VideoWebviewController<T> {
  static const String videoScriptMessagePrefix = 'kazumiVideo:';
  static const String inAppVideoBridgeName = 'KazumiVideoBridge';
  static const String inAppPostMessageExpr =
      "window.flutter_inappwebview.callHandler('$inAppVideoBridgeName', payload)";
  static const String windowsPostMessageExpr =
      'window.chrome.webview.postMessage(payload)';
  static const String linuxPostMessageExpr =
      'window.webkit.messageHandlers.msgToNative.postMessage(payload)';

  // WebView controller.
  T? webviewController;

  // Retry count
  int count = 0;
  // Last watched position
  int offset = 0;
  bool isIframeLoaded = false;
  bool isVideoSourceLoaded = false;
  String customVideoScript = '';

  bool get hasCustomVideoScript => customVideoScript.trim().isNotEmpty;

  /// WebView initialization method.
  Future<void> init();

  final StreamController<bool> initEventController =
      StreamController<bool>.broadcast();

  // Stream to notify when the webview is initialized
  Stream<bool> get onInitialized => initEventController.stream;

  final StreamController<String> logEventController =
      StreamController<String>.broadcast();

  // Stream to subscribe to webview logs
  Stream<String> get onLog => logEventController.stream;

  final StreamController<bool> videoLoadingEventController =
      StreamController<bool>.broadcast();

  // Stream to notify when the video source is loaded
  Stream<bool> get onVideoLoading => videoLoadingEventController.stream;

  // Stream to notify when a video source URL is resolved, including its
  // playback offset and any format information confirmed by the parser.
  final StreamController<VideoParserEvent> _videoParserEventController =
      StreamController<VideoParserEvent>.broadcast();

  Stream<VideoParserEvent> get onVideoURLParser =>
      _videoParserEventController.stream;

  @protected
  void notifyVideoSourceResolved(
    String url, {
    VideoSourceFormat format = VideoSourceFormat.auto,
  }) {
    _videoParserEventController.add((
      url: url,
      offset: offset,
      format: format,
    ));
  }

  /// Wraps a rule's [script] in an async bootstrap that exposes
  /// `window.KazumiVideo` (`resolve`, `log`, `fail`) over [postMessageExpr].
  static String buildVideoScriptBootstrap(
    String script, {
    required String postMessageExpr,
  }) {
    return '''
(function() {
  if (window.location.href === 'about:blank') return;
  var __settled = false;
  function __post(data) {
    var payload = '$videoScriptMessagePrefix' + JSON.stringify(data);
    $postMessageExpr;
  }
  window.KazumiVideo = {
    log: function(m) { try { __post({ type: 'log', message: String(m) }); } catch (e) {} },
    resolve: function(url) {
      if (__settled) return;
      try {
        var raw = typeof url === 'string' ? url.trim() : '';
        if (!raw) return window.KazumiVideo.fail('Empty video URL');
        var resolved = new URL(raw, window.location.href).href;
        __settled = true;
        __post({ type: 'resolve', url: resolved });
      } catch (e) { window.KazumiVideo.fail(e && e.message ? e.message : e); }
    },
    fail: function(m) {
      if (__settled) return;
      __settled = true;
      try { __post({ type: 'fail', message: String(m || 'Video script failed') }); } catch (e) {}
    }
  };
  Promise.resolve().then(async function() {
$script
  }).then(function(r) {
    if (!__settled && typeof r === 'string' && r.trim()) window.KazumiVideo.resolve(r);
  }).catch(function(e) { window.KazumiVideo.fail(e && e.message ? e.message : e); });
})();
''';
  }

  @protected
  Future<void> runCustomVideoScript(
    String postMessageExpr,
    Future<void> Function(String script) eval,
  ) async {
    if (!hasCustomVideoScript || isVideoSourceLoaded) return;
    try {
      await eval(
        buildVideoScriptBootstrap(
          customVideoScript,
          postMessageExpr: postMessageExpr,
        ),
      );
    } catch (e) {
      logEventController.add('[VideoScript] Inject error: $e');
    }
  }

  /// Handles a native message emitted by `window.KazumiVideo`.
  /// Returns true when [message] carries [videoScriptMessagePrefix].
  @protected
  bool handleVideoScriptMessage(String message) {
    if (!message.startsWith(videoScriptMessagePrefix)) return false;
    try {
      final decoded =
          jsonDecode(message.substring(videoScriptMessagePrefix.length));
      if (decoded is! Map<String, dynamic>) return true;
      final type = decoded['type'];
      if (type == 'log') {
        logEventController.add('[VideoScript] ${decoded['message'] ?? ''}');
        return true;
      }
      if (!hasCustomVideoScript || isVideoSourceLoaded) return true;
      if (type == 'resolve') {
        final url = decoded['url']?.toString().trim() ?? '';
        final uri = Uri.tryParse(url);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          _failVideoScript('Invalid video URL: $url');
          return true;
        }
        logEventController.add('Loading video source (script): $url');
        isIframeLoaded = true;
        isVideoSourceLoaded = true;
        videoLoadingEventController.add(false);
        unloadPage();
        notifyVideoSourceResolved(url);
      } else if (type == 'fail') {
        final msg = decoded['message']?.toString().trim() ?? '';
        _failVideoScript(msg.isEmpty ? 'Video script failed' : msg);
      }
    } catch (e) {
      logEventController.add('[VideoScript] Bridge parse error: $e');
    }
    return true;
  }

  void _failVideoScript(String message) {
    logEventController.add('[VideoScript] Failed: $message');
    isVideoSourceLoaded = true;
    videoLoadingEventController.add(false);
    unloadPage();
    if (!_videoParserEventController.isClosed &&
        _videoParserEventController.hasListener) {
      _videoParserEventController.addError(
        VideoSourceNotFoundException(message),
      );
    }
  }

  /// Playlists fetched by non-GET requests cannot be replayed by URL, so they
  /// are played from a local copy of [body].
  @protected
  Future<void> notifySniffedSource(
    String url, {
    String? method,
    String? body,
    VideoSourceFormat format = VideoSourceFormat.auto,
  }) async {
    if (method == null || body == null || method.toUpperCase() == 'GET') {
      notifyVideoSourceResolved(url, format: format);
      return;
    }
    final playlist = M3u8Parser.absolutizeUris(body, url);
    final name = 'kazumi_${md5.convert(utf8.encode(playlist))}.m3u8';
    final file = File(path.join(await getPlayerTempPath(), name));
    await file.writeAsString(playlist);
    logEventController.add('Loading $method playlist body from $url');
    notifyVideoSourceResolved(file.path, format: VideoSourceFormat.hls);
  }

  void disposeEventControllers() {
    if (!initEventController.isClosed) {
      initEventController.close();
    }
    if (!logEventController.isClosed) {
      logEventController.close();
    }
    if (!videoLoadingEventController.isClosed) {
      videoLoadingEventController.close();
    }
    if (!_videoParserEventController.isClosed) {
      _videoParserEventController.close();
    }
  }

  /// WebView load URL method.
  Future<void> loadUrl(
    String url,
    bool useLegacyParser, {
    int offset = 0,
    String videoScript = '',
  });

  /// WebView unload page method.
  Future<void> unloadPage();

  /// WebView dispose method.
  Future<void> dispose();
}

class VideoWebviewControllerFactory {
  static VideoWebviewController getController() {
    if (Platform.isWindows) {
      return VideoWebviewWindowsImpl();
    }
    if (Platform.isLinux) {
      return VideoWebviewLinuxImpl();
    }
    if (Platform.isMacOS || Platform.isIOS) {
      return VideoWebviewAppleImpl();
    }
    if (Platform.isAndroid &&
        WebViewFeatureService.isDocumentStartScriptSupported) {
      return VideoWebviewAndroidImpl();
    }
    return VideoWebviewImpl();
  }
}

extension InAppVideoScriptBridge
    on VideoWebviewController<PlatformInAppWebViewController> {
  void registerVideoScriptHandler() {
    webviewController?.addJavaScriptHandler(
      handlerName: VideoWebviewController.inAppVideoBridgeName,
      callback: (args) {
        if (args.isNotEmpty) handleVideoScriptMessage(args[0].toString());
      },
    );
  }

  Future<void> injectCustomVideoScript([Object? url]) =>
      url?.toString() == 'about:blank'
          ? Future.value()
          : runCustomVideoScript(
              VideoWebviewController.inAppPostMessageExpr,
              (js) =>
                  webviewController?.evaluateJavascript(source: js) ??
                  Future.value(),
            );
}
