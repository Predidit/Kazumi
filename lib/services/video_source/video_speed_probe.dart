import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/request/core/dio_factory.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/video_source/video_source_format.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/services/video_source/webview_video_source_service.dart';
import 'package:kazumi/utils/m3u8_ad_filter.dart';
import 'package:kazumi/utils/m3u8_parser.dart';

enum VideoProbeStage { queued, episodes, resolving, downloading, done, failed }

/// How smooth a source's video is likely to play.
enum VideoGrade {
  fast('流畅', 3),
  ok('一般', 2),
  slow('卡顿', 1),
  failed('失败', 0);

  const VideoGrade(this.label, this.stars);
  final String label;
  final int stars;
}

/// Outcome of loading the first episode's video of one source.
class VideoProbeResult {
  const VideoProbeResult(
    this.stage, {
    this.startupMs,
    this.firstByteMs,
    this.bytesPerSecond,
    this.realtimeFactor,
    this.isHls = false,
    this.error,
  });

  final VideoProbeStage stage;

  /// From "open episode" to having the first segment / first 1 MB: roughly
  /// how long the player needs before the first frame.
  final int? startupMs;

  /// Time to the first media byte after the video URL is known.
  final int? firstByteMs;

  /// Sustained download speed of the media itself.
  final double? bytesPerSecond;

  /// HLS only: seconds of video downloaded per second of wall time.
  /// Above 1 means it downloads faster than it plays.
  final double? realtimeFactor;

  final bool isHls;
  final String? error;

  bool get isRunning =>
      stage != VideoProbeStage.done && stage != VideoProbeStage.failed;

  String get stageLabel => switch (stage) {
        VideoProbeStage.queued => '排队测速',
        VideoProbeStage.episodes => '读取剧集',
        VideoProbeStage.resolving => '解析视频地址',
        VideoProbeStage.downloading => '下载测速',
        VideoProbeStage.done => '完成',
        VideoProbeStage.failed => '失败',
      };

  VideoGrade? get grade {
    if (stage == VideoProbeStage.failed) return VideoGrade.failed;
    if (stage != VideoProbeStage.done) return null;
    VideoGrade g;
    final rt = realtimeFactor;
    final bps = bytesPerSecond ?? 0;
    if (rt != null) {
      g = rt >= 4
          ? VideoGrade.fast
          : rt >= 1.5
              ? VideoGrade.ok
              : VideoGrade.slow;
    } else {
      // Progressive files: ~5 Mbps keeps 1080p anime fed.
      g = bps >= 2 * _mb
          ? VideoGrade.fast
          : bps >= 0.6 * _mb
              ? VideoGrade.ok
              : VideoGrade.slow;
    }
    if (g == VideoGrade.fast && (startupMs ?? 0) > 12000) g = VideoGrade.ok;
    return g;
  }

  static const double _mb = 1024 * 1024;
}

String formatSpeed(double? bytesPerSecond) {
  if (bytesPerSecond == null || bytesPerSecond <= 0) return '';
  final mb = bytesPerSecond / (1024 * 1024);
  if (mb >= 1) return '${mb.toStringAsFixed(1)} MB/s';
  return '${(bytesPerSecond / 1024).toStringAsFixed(0)} KB/s';
}

/// Measures how fast each source actually delivers video: episode list,
/// video URL resolution through the same WebView the player uses, then a
/// short download of the first segments (HLS) or first megabytes (MP4).
///
/// Probes run one at a time so they do not compete with each other.
class VideoSpeedProbe {
  static const _resolveTimeout = Duration(seconds: 25);
  static const _downloadBudget = Duration(seconds: 8);
  static const _byteBudget = 4 * 1024 * 1024;
  static const _startupBytes = 1024 * 1024;
  static const _maxSegments = 4;

  WebViewVideoSourceService? _resolver;
  Future<void> _tail = Future<void>.value();
  bool _disposed = false;
  int _generation = 0;
  CancelToken? _http;
  RuleCancelToken? _rules;

  /// Queues a probe; [onUpdate] receives every stage change.
  Future<void> probe(
    Plugin plugin,
    SearchItem item,
    void Function(VideoProbeResult) onUpdate,
  ) {
    final generation = _generation;
    onUpdate(const VideoProbeResult(VideoProbeStage.queued));
    final run = _tail.then((_) async {
      if (_disposed || generation != _generation) return;
      await _run(plugin, item, onUpdate, generation);
    });
    _tail = run.catchError((Object _) {});
    return run;
  }

  /// Drops queued probes and aborts the running one.
  void cancelAll() {
    _generation++;
    _http?.cancel();
    _rules?.cancel();
    _resolver?.cancel();
  }

  Future<void> dispose() async {
    _disposed = true;
    cancelAll();
    await _resolver?.dispose();
    _resolver = null;
  }

  Future<void> _run(
    Plugin plugin,
    SearchItem item,
    void Function(VideoProbeResult) onUpdate,
    int generation,
  ) async {
    bool live() => !_disposed && generation == _generation;
    final clock = Stopwatch()..start();
    try {
      onUpdate(const VideoProbeResult(VideoProbeStage.episodes));
      final rules = _rules = RuleCancelToken();
      final roads = await plugin.queryChapterRoads(item.src, cancelToken: rules);
      if (!live()) return;
      final first = roads.where((r) => r.data.isNotEmpty).firstOrNull;
      if (first == null) throw const _ProbeError('没有剧集');
      final episodeUrl = plugin.buildFullUrl(first.data.first);

      onUpdate(const VideoProbeResult(VideoProbeStage.resolving));
      final resolver = _resolver ??= WebViewVideoSourceService();
      final VideoSource source;
      try {
        source = await resolver.resolve(
          episodeUrl,
          useLegacyParser: plugin.useLegacyParser,
          timeout: _resolveTimeout,
        );
      } on VideoSourceTimeoutException {
        throw const _ProbeError('解析超时');
      }
      if (!live()) return;

      onUpdate(const VideoProbeResult(VideoProbeStage.downloading));
      final headers = plugin.buildHttpHeaders();
      final http = _http = CancelToken();
      final hls = source.format == VideoSourceFormat.hls ||
          Uri.tryParse(source.url)?.path.toLowerCase().endsWith('.m3u8') ==
              true;
      final result = hls
          ? await _measureHls(source.url, headers, http, clock)
          : await _measureFile(source.url, headers, http, clock);
      if (!live()) return;
      onUpdate(result);
    } on VideoSourceCancelledException {
      return;
    } catch (e) {
      if (!live()) return;
      final message = e is _ProbeError ? e.message : _describe(e);
      KazumiLogger().i('VideoSpeedProbe: ${plugin.name} failed: $e');
      onUpdate(VideoProbeResult(VideoProbeStage.failed, error: message));
    }
  }

  static String _describe(Object e) {
    if (e is DioException) {
      final code = e.response?.statusCode;
      if (code != null) return 'HTTP $code';
      return switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout =>
          '连接超时',
        DioExceptionType.cancel => '已取消',
        _ => '连接失败',
      };
    }
    final text = e.toString();
    if (text.contains('403')) return 'HTTP 403';
    if (text.contains('404')) return 'HTTP 404';
    return '加载失败';
  }

  Future<Response<ResponseBody>> _open(
    String url,
    Map<String, String> headers,
    CancelToken token, {
    String? range,
  }) {
    return DioFactory.downloadDio.get<ResponseBody>(
      url,
      options: Options(
        headers: {...headers, if (range != null) 'range': range},
        responseType: ResponseType.stream,
        receiveTimeout: const Duration(seconds: 10),
      ),
      cancelToken: token,
    );
  }

  Future<String> _text(
    String url,
    Map<String, String> headers,
    CancelToken token,
  ) async {
    final response = await DioFactory.downloadDio.get<String>(
      url,
      options: Options(
        headers: headers,
        responseType: ResponseType.plain,
        receiveTimeout: const Duration(seconds: 10),
      ),
      cancelToken: token,
    );
    return response.data ?? '';
  }

  /// Progressive file (MP4 etc.): read up to the byte/time budget.
  Future<VideoProbeResult> _measureFile(
    String url,
    Map<String, String> headers,
    CancelToken token,
    Stopwatch clock,
  ) async {
    final requestAt = clock.elapsedMilliseconds;
    final response = await _open(url, headers, token,
        range: 'bytes=0-${_byteBudget - 1}');
    final stream = response.data!.stream;
    var bytes = 0;
    int? firstByteAt;
    int? startupAt;
    final started = Stopwatch()..start();
    final head = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      firstByteAt ??= clock.elapsedMilliseconds;
      if (head.length < 16) head.add(chunk);
      bytes += chunk.length;
      if (startupAt == null && bytes >= _startupBytes) {
        startupAt = clock.elapsedMilliseconds;
      }
      if (bytes >= _byteBudget || started.elapsed >= _downloadBudget) break;
    }
    token.cancel();
    // Some sites serve an m3u8 without the extension.
    final prefix = utf8.decode(head.takeBytes().take(7).toList(),
        allowMalformed: true);
    if (prefix.startsWith('#EXTM3U')) {
      return _measureHls(url, headers, _http = CancelToken(), clock);
    }
    final seconds = started.elapsedMilliseconds / 1000;
    return VideoProbeResult(
      VideoProbeStage.done,
      firstByteMs: firstByteAt == null ? null : firstByteAt - requestAt,
      startupMs: startupAt ?? clock.elapsedMilliseconds,
      bytesPerSecond: seconds > 0 ? bytes / seconds : null,
    );
  }

  /// HLS: playlist (best variant), then the first few segments after ad
  /// filtering, the same ones the player starts with.
  Future<VideoProbeResult> _measureHls(
    String url,
    Map<String, String> headers,
    CancelToken token,
    Stopwatch clock,
  ) async {
    var playlistUrl = url;
    var content = await _text(playlistUrl, headers, token);
    if (M3u8Parser.detectType(content) == M3u8Type.master) {
      final master = M3u8Parser.parseMasterPlaylist(content, playlistUrl);
      if (master.variants.isEmpty) throw const _ProbeError('播放列表为空');
      playlistUrl = master.bestVariant.uri;
      content = await _text(playlistUrl, headers, token);
    }
    final media = M3u8Parser.parseMediaPlaylist(content, playlistUrl);
    var segments = await M3u8Parser.resolveNestedSegments(
      media.segments,
      (u) => _text(u, headers, token),
    );
    segments = M3u8AdFilter.filterAds(segments);
    if (segments.isEmpty) throw const _ProbeError('播放列表为空');

    var bytes = 0;
    var mediaSeconds = 0.0;
    int? firstByteMs;
    int? startupMs;
    final started = Stopwatch()..start();
    for (final segment in segments.take(_maxSegments)) {
      final requestAt = clock.elapsedMilliseconds;
      final response = await _open(segment.uri, headers, token);
      var segmentBytes = 0;
      await for (final chunk in response.data!.stream) {
        firstByteMs ??= clock.elapsedMilliseconds - requestAt;
        segmentBytes += chunk.length;
      }
      bytes += segmentBytes;
      mediaSeconds += segment.duration;
      startupMs ??= clock.elapsedMilliseconds;
      if (bytes >= _byteBudget || started.elapsed >= _downloadBudget) break;
    }
    final seconds = started.elapsedMilliseconds / 1000;
    return VideoProbeResult(
      VideoProbeStage.done,
      isHls: true,
      firstByteMs: firstByteMs,
      startupMs: startupMs,
      bytesPerSecond: seconds > 0 ? bytes / seconds : null,
      realtimeFactor: seconds > 0 && mediaSeconds > 0
          ? mediaSeconds / seconds
          : null,
    );
  }
}

class _ProbeError implements Exception {
  const _ProbeError(this.message);
  final String message;
  @override
  String toString() => message;
}
