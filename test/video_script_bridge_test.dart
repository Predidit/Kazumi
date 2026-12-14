import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/webview/video/video_webview_controller.dart';

class _FakeVideoWebviewController extends VideoWebviewController<Object> {
  int unloadCount = 0;

  @override
  Future<void> init() async {}

  @override
  Future<void> loadUrl(
    String url,
    bool useLegacyParser, {
    int offset = 0,
    String videoScript = '',
  }) async {
    this.offset = offset;
    customVideoScript = videoScript;
    isIframeLoaded = false;
    isVideoSourceLoaded = false;
  }

  @override
  Future<void> unloadPage() async {
    unloadCount++;
    customVideoScript = '';
  }

  @override
  Future<void> dispose() async {
    disposeEventControllers();
  }

  String wrap(String script, String postExpr) =>
      VideoWebviewController.buildVideoScriptBootstrap(
        script,
        postMessageExpr: postExpr,
      );

  bool receive(String message) => handleVideoScriptMessage(message);
}

void main() {
  group('Plugin.videoScript', () {
    test(
      'omits blank videoScript from toJson and preserves non-empty script',
      () {
        final pristine = Plugin.fromTemplate();
        expect(pristine.videoScript, isEmpty);
        expect(pristine.toJson().containsKey('videoScript'), isFalse);

        final scripted = Plugin.fromJson({
          ...pristine.toJson(),
          'videoScript': 'return "https://cdn.example.com/1.m3u8";',
        });
        final restored = Plugin.fromJson(scripted.toJson());
        expect(
          scripted.toJson()['videoScript'],
          'return "https://cdn.example.com/1.m3u8";',
        );
        expect(
          restored.videoScript,
          'return "https://cdn.example.com/1.m3u8";',
        );
      },
    );
  });

  group('VideoWebviewController videoScript bridge', () {
    late _FakeVideoWebviewController controller;

    setUp(() {
      controller = _FakeVideoWebviewController();
    });

    tearDown(() async {
      await controller.dispose();
    });

    test(
      'bootstrap script wraps script in async IIFE with KazumiVideo bridge',
      () {
        final wrapped = controller.wrap(
          'return await getUrl();',
          'window.chrome.webview.postMessage(payload)',
        );
        expect(wrapped, contains("window.location.href === 'about:blank'"));
        expect(wrapped, contains('window.KazumiVideo = {'));
        expect(wrapped, contains('window.chrome.webview.postMessage(payload)'));
        expect(wrapped, contains('return await getUrl();'));
      },
    );

    test('handles resolve once and ignores duplicates', () async {
      await controller.loadUrl(
        'https://example.com/play/1',
        false,
        offset: 42,
        videoScript: 'KazumiVideo.resolve("https://cdn.example.com/v.m3u8");',
      );

      final events = <VideoParserEvent>[];
      final sub = controller.onVideoURLParser.listen(events.add);
      addTearDown(sub.cancel);

      expect(controller.receive('unrelated:message'), isFalse);

      final payload =
          '${VideoWebviewController.videoScriptMessagePrefix}'
          '${jsonEncode({'type': 'resolve', 'url': 'https://cdn.example.com/v.m3u8'})}';
      expect(controller.receive(payload), isTrue);
      // Duplicate resolve or late fail after settled must be ignored.
      expect(controller.receive(payload), isTrue);
      expect(
        controller.receive(
          '${VideoWebviewController.videoScriptMessagePrefix}'
          '${jsonEncode({'type': 'fail', 'message': 'late error'})}',
        ),
        isTrue,
      );

      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.url, 'https://cdn.example.com/v.m3u8');
      expect(events.single.offset, 42);
      expect(controller.unloadCount, 1);
      expect(controller.hasCustomVideoScript, isFalse);
    });

    test('fails fast on fail message and invalid URL', () async {
      await controller.loadUrl(
        'https://example.com/play/1',
        false,
        videoScript: 'KazumiVideo.fail("login required");',
      );

      final errorFuture = controller.onVideoURLParser.first;
      controller.receive(
        '${VideoWebviewController.videoScriptMessagePrefix}'
        '${jsonEncode({'type': 'fail', 'message': 'login required'})}',
      );

      await expectLater(
        errorFuture,
        throwsA(
          isA<VideoSourceNotFoundException>().having(
            (e) => e.message,
            'message',
            'login required',
          ),
        ),
      );
      expect(controller.unloadCount, 1);

      await controller.loadUrl(
        'https://example.com/play/2',
        false,
        videoScript: 'KazumiVideo.resolve("javascript:alert(1)");',
      );
      final invalidUrlError = controller.onVideoURLParser.first;
      controller.receive(
        '${VideoWebviewController.videoScriptMessagePrefix}'
        '${jsonEncode({'type': 'resolve', 'url': 'javascript:alert(1)'})}',
      );
      await expectLater(
        invalidUrlError,
        throwsA(isA<VideoSourceNotFoundException>()),
      );
    });

    test('forwards log messages to onLog stream', () async {
      final logs = <String>[];
      final sub = controller.onLog.listen(logs.add);
      addTearDown(sub.cancel);

      controller.receive(
        '${VideoWebviewController.videoScriptMessagePrefix}'
        '${jsonEncode({'type': 'log', 'message': 'clicked play'})}',
      );

      await Future<void>.delayed(Duration.zero);
      expect(logs, ['[VideoScript] clicked play']);
    });
  });
}
