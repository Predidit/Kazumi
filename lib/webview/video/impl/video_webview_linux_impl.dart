import 'dart:async';
import 'dart:convert';
import 'package:kazumi/webview/video/video_webview_controller.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:webkit_webview/webkit_webview.dart';
import 'package:kazumi/utils/media.dart';

class VideoWebviewLinuxImpl extends VideoWebviewController<WebkitWebview> {
  bool bridgeInited = false;

  @override
  Future<void> init() async {
    final proxyConfig = _getProxyConfiguration();
    webviewController ??= await WebkitWindow.create(
      configuration: WebkitConfiguration(
        headless: true,
        proxy: proxyConfig,
        userScripts: const [
          WebkitUserScript(
              source: blobScript,
              injectionTime: WebkitUserScriptInjectionTime.documentStart,
              forAllFrames: true),
          WebkitUserScript(
              source: iframeScript,
              injectionTime: WebkitUserScriptInjectionTime.documentEnd,
              forAllFrames: true),
          WebkitUserScript(
              source: videoScript,
              injectionTime: WebkitUserScriptInjectionTime.documentEnd,
              forAllFrames: true)
        ],
      ),
    );
    webviewController!.isNavigating
      ..removeListener(_onNavigationChanged)
      ..addListener(_onNavigationChanged);
    bridgeInited = false;
    initEventController.add(true);
  }

  WebkitProxy? _getProxyConfiguration() {
    final bool proxyEnable = GStorage.getSetting(SettingsKeys.proxyEnable);
    if (!proxyEnable) {
      return null;
    }

    final String proxyUrl = GStorage.getSetting(SettingsKeys.proxyUrl);
    final parsed = ProxyUtils.parseProxyUrl(proxyUrl);
    if (parsed == null) {
      return null;
    }

    final (host, port) = parsed;
    KazumiLogger().i('WebView: 代理设置成功 $host:$port');
    return WebkitProxy(host: host, port: port);
  }

  Future<void> initBridge(bool useLegacyParser) async {
    await initJSBridge(useLegacyParser);
    bridgeInited = true;
  }

  @override
  Future<void> loadUrl(String url, bool useLegacyParser,
      {int offset = 0, String videoScript = ''}) async {
    await unloadPage();
    if (!bridgeInited) {
      await initBridge(useLegacyParser);
    }
    count = 0;
    this.offset = offset;
    customVideoScript = videoScript;
    isIframeLoaded = false;
    isVideoSourceLoaded = false;
    videoLoadingEventController.add(true);
    webviewController!.launch(url);
  }

  void _onNavigationChanged() {
    if (webviewController?.isNavigating.value == false) {
      unawaited(runCustomVideoScript(
        VideoWebviewController.linuxPostMessageExpr,
        (js) => webviewController?.evaluateJavaScript(js) ?? Future.value(),
      ));
    }
  }

  @override
  Future<void> unloadPage() async {
    customVideoScript = '';
    await redirect2Blank();
  }

  @override
  Future<void> dispose() async {
    webviewController?.isNavigating.removeListener(_onNavigationChanged);
    webviewController?.close();
    webviewController = null;
    bridgeInited = false;
    disposeEventControllers();
  }

  Future<void> initJSBridge(bool useLegacyParser) async {
    webviewController!.addOnWebMessageReceivedCallback((message) async {
      if (handleVideoScriptMessage(message)) return;
      if (hasCustomVideoScript) return;
      if (message.startsWith('playlistMessage:')) {
        final data = jsonDecode(message.substring('playlistMessage:'.length));
        final String url = data['url'];
        logEventController.add('Callback received: [playlist] $url');
        if (url.contains('http') && !isVideoSourceLoaded) {
          logEventController.add('Loading video source: $url');
          isIframeLoaded = true;
          isVideoSourceLoaded = true;
          videoLoadingEventController.add(false);
          unloadPage();
          notifySniffedSource(url, method: data['method'], body: data['body']);
        }
        return;
      }
      if (message.contains('iframeMessage:')) {
        String messageItem =
            Uri.encodeFull(message.replaceFirst('iframeMessage:', ''));
        logEventController
            .add('Callback received: [iframe] ${Uri.decodeFull(messageItem)}');
        if ((messageItem.contains('http') || messageItem.startsWith('//')) &&
            !messageItem.contains('googleads') &&
            !messageItem.contains('googlesyndication.com') &&
            !messageItem.contains('prestrain.html') &&
            !messageItem.contains('prestrain%2Ehtml') &&
            !messageItem.contains('adtrafficquality')) {
          if (decodeVideoSource(messageItem) != Uri.encodeFull(messageItem) &&
              useLegacyParser) {
            logEventController.add('Parsing video source $messageItem');
            isIframeLoaded = true;
            isVideoSourceLoaded = true;
            videoLoadingEventController.add(false);
            logEventController
                .add('Loading video source ${decodeVideoSource(messageItem)}');
            unloadPage();
            final videoUrl = decodeVideoSource(messageItem);
            notifyVideoSourceResolved(videoUrl);
          }
        }
      }
      if (message.contains('videoMessage:')) {
        String messageItem =
            Uri.encodeFull(message.replaceFirst('videoMessage:', ''));
        logEventController
            .add('Callback received: [video] ${Uri.decodeFull(messageItem)}');
        if (messageItem.contains('http')) {
          String videoUrl = Uri.decodeFull(messageItem);
          logEventController.add('Loading video source: $videoUrl');
          isIframeLoaded = true;
          isVideoSourceLoaded = true;
          videoLoadingEventController.add(false);
          unloadPage();
          notifyVideoSourceResolved(videoUrl);
        }
      }
    });
  }

  static const String iframeScript = """
    var iframes = document.getElementsByTagName('iframe');
    for (var i = 0; i < iframes.length; i++) {
        var iframe = iframes[i];
        var src = iframe.getAttribute('src');
        if (src) {
          window.webkit.messageHandlers.msgToNative.postMessage('iframeMessage:' + src);
        }
    }
  """;

  static const String videoScript = """
    function processVideoElement(video) {
      let src = video.getAttribute('src');
      if (src && src.includes('http') && !src.startsWith('blob:') && !src.includes('googleads')) {
        src = video.src;
        window.webkit.messageHandlers.msgToNative.postMessage('videoMessage:' + src);
        return;
      }
      const sources = video.getElementsByTagName('source');
      for (let source of sources) {
        src = source.getAttribute('src');
        if (src && src.includes('http') && !src.startsWith('blob:') && !src.includes('googleads')) {
          src = source.src;
          window.webkit.messageHandlers.msgToNative.postMessage('videoMessage:' + src);
          return;
        }
      }
    }

    document.querySelectorAll('video').forEach(processVideoElement);

    const _observer = new MutationObserver((mutations) => {
      mutations.forEach(mutation => {
        if (mutation.type === 'attributes' && mutation.target.nodeName === 'VIDEO') {
          processVideoElement(mutation.target);
        }
        mutation.addedNodes.forEach(node => {
          if (node.nodeName === 'VIDEO') processVideoElement(node);
          if (node.querySelectorAll) {
            node.querySelectorAll('video').forEach(processVideoElement);
          }
        });
      });  
    });

    _observer.observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ['src']
    });
  """;

  static const String blobScript = """
    const _fetchMethods = new WeakMap();
    const _fetch = window.fetch;
    if (_fetch) {
        window.fetch = function (input, init) {
            const method = String((init && init.method) || (input && input.method) || 'GET').toUpperCase();
            return _fetch.apply(window, arguments).then((response) => {
                _fetchMethods.set(response, method);
                return response;
            });
        };
    }

    function postPlaylist(url, method, body) {
        window.webkit.messageHandlers.msgToNative.postMessage('playlistMessage:' + JSON.stringify({ url: String(url), method: String(method), body: body }));
    }

    const _r_text = window.Response.prototype.text;
    window.Response.prototype.text = function () {
        return new Promise((resolve, reject) => {
            _r_text.call(this).then((text) => {
                resolve(text);
                if (text.trim().startsWith("#EXTM3U")) {
                    postPlaylist(this.url, _fetchMethods.get(this) || 'GET', text);
                }
            }).catch(reject);
        });
    }

    const _open = window.XMLHttpRequest.prototype.open;
    window.XMLHttpRequest.prototype.open = function (...args) {
        this.addEventListener("load", () => {
            try {
                let content = this.responseText;
                if (content.trim().startsWith("#EXTM3U")) {
                    postPlaylist(args[1], args[0], content);
                };
            } catch { }
        });
        return _open.apply(this, args);
    }
  """;

  Future<void> redirect2Blank() async {
    webviewController?.launch("about:blank");
  }
}
