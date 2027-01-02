class M3u8Key {
  final String method;
  final String uri;
  final String? iv;

  M3u8Key({required this.method, required this.uri, this.iv});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is M3u8Key &&
          method == other.method &&
          uri == other.uri &&
          iv == other.iv;

  @override
  int get hashCode => Object.hash(method, uri, iv);

  @override
  String toString() {
    final sb = StringBuffer('#EXT-X-KEY:METHOD=$method,URI="$uri"');
    if (iv != null) {
      sb.write(',IV=$iv');
    }
    return sb.toString();
  }
}

typedef M3u8ByteRange = ({int offset, int length});

/// Media initialization section declared by `#EXT-X-MAP`.
class M3u8Map {
  final String uri;
  final M3u8ByteRange? byteRange;

  /// Key in effect where the tag appears, which may differ from segment keys.
  final M3u8Key? key;

  M3u8Map({required this.uri, this.byteRange, this.key});

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is M3u8Map &&
          uri == other.uri &&
          byteRange == other.byteRange &&
          key == other.key;

  @override
  int get hashCode => Object.hash(uri, byteRange, key);
}

class M3u8Segment {
  final double duration;
  final String uri;
  final M3u8ByteRange? byteRange;
  final int discontinuityGroup;
  final M3u8Key? key;
  final M3u8Map? map;

  M3u8Segment({
    required this.duration,
    required this.uri,
    this.byteRange,
    required this.discontinuityGroup,
    this.key,
    this.map,
  });
}

class M3u8Variant {
  final int bandwidth;
  final String? resolution;
  final String uri;
  final String? audioGroup;

  M3u8Variant({
    required this.bandwidth,
    this.resolution,
    required this.uri,
    this.audioGroup,
  });
}

class M3u8MasterPlaylist {
  final List<M3u8Variant> variants;

  /// Default audio playlist per group, null when muxed into the variant.
  final Map<String, String?> audioUris;

  M3u8MasterPlaylist({required this.variants, required this.audioUris});

  M3u8Variant get bestVariant {
    return variants.reduce((a, b) => a.bandwidth > b.bandwidth ? a : b);
  }
}

class M3u8MediaPlaylist {
  final List<M3u8Segment> segments;
  final double targetDuration;
  final bool isVod;

  M3u8MediaPlaylist({
    required this.segments,
    required this.targetDuration,
    required this.isVod,
  });
}

enum M3u8Type { master, media }

class M3u8Parser {
  static M3u8Type detectType(String content) {
    if (content.contains('#EXT-X-STREAM-INF')) {
      return M3u8Type.master;
    }
    return M3u8Type.media;
  }

  static String resolveUrl(String baseUrl, String relativeUrl) {
    if (relativeUrl.startsWith('http://') ||
        relativeUrl.startsWith('https://')) {
      return relativeUrl;
    }
    final baseUri = Uri.parse(baseUrl);
    if (relativeUrl.startsWith('/')) {
      return '${baseUri.scheme}://${baseUri.host}${baseUri.hasPort ? ':${baseUri.port}' : ''}$relativeUrl';
    }
    final basePath = baseUrl.substring(0, baseUrl.lastIndexOf('/') + 1);
    return '$basePath$relativeUrl';
  }

  /// Resolves relative URIs in [content] against [baseUrl].
  static String absolutizeUris(String content, String baseUrl) {
    final base = Uri.parse(baseUrl);
    String resolve(String reference) {
      final uri = Uri.tryParse(reference);
      if (uri == null || uri.hasScheme) return reference;
      return base.resolveUri(uri).toString();
    }

    return content.split('\n').map((line) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) return line;
      if (!trimmed.startsWith('#')) {
        return line.replaceFirst(trimmed, resolve(trimmed));
      }
      return line.replaceAllMapped(
        RegExp(r'URI="([^"]*)"'),
        (match) => 'URI="${resolve(match[1]!)}"',
      );
    }).join('\n');
  }

  static M3u8MasterPlaylist parseMasterPlaylist(
      String content, String baseUrl) {
    final lines = content.split('\n').map((l) => l.trim()).toList();
    final variants = <M3u8Variant>[];
    final audioUris = <String, String?>{};

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        final attrs = line.substring('#EXT-X-STREAM-INF:'.length);
        int bandwidth = 0;
        String? resolution;

        final bandwidthMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(attrs);
        if (bandwidthMatch != null) {
          bandwidth = int.parse(bandwidthMatch.group(1)!);
        }

        final resolutionMatch =
            RegExp(r'RESOLUTION=([^\s,]+)').firstMatch(attrs);
        if (resolutionMatch != null) {
          resolution = resolutionMatch.group(1);
        }

        if (i + 1 < lines.length && !lines[i + 1].startsWith('#')) {
          final uri = resolveUrl(baseUrl, lines[i + 1]);
          variants.add(M3u8Variant(
              bandwidth: bandwidth,
              resolution: resolution,
              uri: uri,
              audioGroup: _quotedAttribute(attrs, 'AUDIO')));
        }
      } else if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs = line.substring('#EXT-X-MEDIA:'.length);
        final groupId = _quotedAttribute(attrs, 'GROUP-ID');
        if (groupId != null &&
            attrs.contains('TYPE=AUDIO') &&
            (attrs.contains('DEFAULT=YES') ||
                !audioUris.containsKey(groupId))) {
          final uri = _quotedAttribute(attrs, 'URI');
          audioUris[groupId] = uri != null ? resolveUrl(baseUrl, uri) : null;
        }
      }
    }

    return M3u8MasterPlaylist(variants: variants, audioUris: audioUris);
  }

  static String? _quotedAttribute(String attrs, String name) =>
      RegExp('(?:^|,)\\s*$name="([^"]*)"').firstMatch(attrs)?.group(1);

  static M3u8MediaPlaylist parseMediaPlaylist(String content, String baseUrl) {
    final lines = content.split('\n').map((l) => l.trim()).toList();
    final segments = <M3u8Segment>[];
    double targetDuration = 0;
    bool hasEndList = false;
    bool isExplicitVod = false;
    bool isLiveEvent = false;
    int currentDiscontinuityGroup = 0;
    M3u8Key? currentKey;
    M3u8Map? currentMap;
    String? currentByteRange;
    double currentDuration = 0;

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i];

      if (line.startsWith('#EXT-X-TARGETDURATION:')) {
        targetDuration =
            double.parse(line.substring('#EXT-X-TARGETDURATION:'.length));
      } else if (line == '#EXT-X-ENDLIST') {
        hasEndList = true;
      } else if (line == '#EXT-X-PLAYLIST-TYPE:VOD') {
        isExplicitVod = true;
      } else if (line == '#EXT-X-PLAYLIST-TYPE:EVENT') {
        isLiveEvent = true;
      } else if (line == '#EXT-X-DISCONTINUITY') {
        currentDiscontinuityGroup++;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        currentKey = _parseKey(line, baseUrl);
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final attrs = line.substring('#EXT-X-MAP:'.length);
        final uri = _quotedAttribute(attrs, 'URI');
        if (uri != null) {
          currentMap = M3u8Map(
            uri: resolveUrl(baseUrl, uri),
            byteRange: _parseByteRange(_quotedAttribute(attrs, 'BYTERANGE')),
            key: currentKey,
          );
        }
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        currentByteRange = line.substring('#EXT-X-BYTERANGE:'.length);
      } else if (line.startsWith('#EXTINF:')) {
        final durationStr = line.substring('#EXTINF:'.length).split(',')[0];
        currentDuration = double.parse(durationStr);
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        final uri = resolveUrl(baseUrl, line);
        final previous = segments.lastOrNull;
        segments.add(M3u8Segment(
          duration: currentDuration,
          uri: uri,
          byteRange: _parseByteRange(
            currentByteRange,
            previous: previous?.uri == uri ? previous?.byteRange : null,
          ),
          discontinuityGroup: currentDiscontinuityGroup,
          key: currentKey,
          map: currentMap,
        ));
        currentDuration = 0;
        currentByteRange = null;
      }
    }

    // Consider it VOD if:
    // 1. Has #EXT-X-ENDLIST, or
    // 2. Has #EXT-X-PLAYLIST-TYPE:VOD, or
    // 3. Has finite segments and is not explicitly a live EVENT stream.
    // Many third-party video sources omit #EXT-X-ENDLIST for VOD content.
    final bool isVod =
        hasEndList || isExplicitVod || (!isLiveEvent && segments.isNotEmpty);

    return M3u8MediaPlaylist(
      segments: segments,
      targetDuration: targetDuration,
      isVod: isVod,
    );
  }

  /// Without an explicit offset, the range continues from [previous].
  static M3u8ByteRange? _parseByteRange(String? value,
      {M3u8ByteRange? previous}) {
    final match = RegExp(r'^\s*(\d+)(?:@(\d+))?').firstMatch(value ?? '');
    if (match == null) return null;
    final offset = match.group(2);
    return (
      offset: offset != null
          ? int.parse(offset)
          : previous != null
              ? previous.offset + previous.length
              : 0,
      length: int.parse(match.group(1)!),
    );
  }

  static M3u8Key? _parseKey(String line, String baseUrl) {
    final attrs = line.substring('#EXT-X-KEY:'.length);

    final methodMatch = RegExp(r'METHOD=([^,]+)').firstMatch(attrs);
    final method = methodMatch?.group(1) ?? 'NONE';

    if (method == 'NONE') return null;

    final uriMatch = RegExp(r'URI="([^"]+)"').firstMatch(attrs);
    final uri = uriMatch != null ? resolveUrl(baseUrl, uriMatch.group(1)!) : '';

    final ivMatch = RegExp(r'IV=(0x[0-9a-fA-F]+)').firstMatch(attrs);
    final iv = ivMatch?.group(1);

    return M3u8Key(method: method, uri: uri, iv: iv);
  }

  static List<M3u8Key> extractUniqueKeys(M3u8MediaPlaylist playlist) {
    final seen = <String>{};
    final keys = <M3u8Key>[];
    for (final seg in playlist.segments) {
      for (final key in [seg.map?.key, seg.key]) {
        if (key != null && seen.add(key.uri)) {
          keys.add(key);
        }
      }
    }
    return keys;
  }

  static String localSegmentName(
      M3u8Segment segment, String prefix, int index) {
    final extension = segment.map != null ? 'm4s' : 'ts';
    return '${prefix}_${index.toString().padLeft(5, '0')}.$extension';
  }

  static String buildLocalMasterM3u8(
    M3u8Variant variant, {
    required String videoUri,
    required String audioUri,
  }) {
    final sb = StringBuffer();
    sb.writeln('#EXTM3U');
    sb.writeln('#EXT-X-VERSION:7');
    sb.writeln('#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="audio",'
        'DEFAULT=YES,AUTOSELECT=YES,URI="$audioUri"');
    sb.writeln(
        '#EXT-X-STREAM-INF:BANDWIDTH=${variant.bandwidth},AUDIO="audio"');
    sb.writeln(videoUri);
    return sb.toString();
  }

  static String buildLocalM3u8(
    List<M3u8Segment> segments, {
    required double targetDuration,
    Map<String, String> keyUriToLocal = const {},
    required Map<M3u8Map, String> mapToLocal,
    String segmentPrefix = 'seg',
  }) {
    final hasMap = segments.any((seg) => seg.map != null);
    final sb = StringBuffer();
    sb.writeln('#EXTM3U');
    sb.writeln('#EXT-X-VERSION:${hasMap ? 7 : 3}');
    sb.writeln('#EXT-X-TARGETDURATION:${targetDuration.ceil()}');
    sb.writeln('#EXT-X-MEDIA-SEQUENCE:0');

    int lastDiscontinuityGroup = 0;
    M3u8Key? lastKey;
    M3u8Map? lastMap;

    void writeKey(M3u8Key? key) {
      if (key == lastKey) return;
      if (key == null) {
        sb.writeln('#EXT-X-KEY:METHOD=NONE');
      } else {
        final localUri = keyUriToLocal[key.uri] ?? key.uri;
        final keySb =
            StringBuffer('#EXT-X-KEY:METHOD=${key.method},URI="$localUri"');
        if (key.iv != null) {
          keySb.write(',IV=${key.iv}');
        }
        sb.writeln(keySb.toString());
      }
      lastKey = key;
    }

    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];

      if (seg.discontinuityGroup != lastDiscontinuityGroup && i > 0) {
        sb.writeln('#EXT-X-DISCONTINUITY');
        lastDiscontinuityGroup = seg.discontinuityGroup;
      }

      final map = seg.map;
      if (map != null && map != lastMap) {
        writeKey(map.key);
        sb.writeln('#EXT-X-MAP:URI="${mapToLocal[map]!}"');
        lastMap = map;
      }
      writeKey(seg.key);

      sb.writeln('#EXTINF:${seg.duration.toStringAsFixed(6)},');
      sb.writeln(localSegmentName(seg, segmentPrefix, i));
    }

    sb.writeln('#EXT-X-ENDLIST');
    return sb.toString();
  }

  static bool _isM3u8Url(String url) {
    final path = Uri.parse(url).path.toLowerCase();
    return path.endsWith('.m3u8');
  }

  /// 展开嵌套 M3U8 片段。
  /// [fetcher] 异步回调，给定 URL 返回 M3U8 文本内容。
  /// [maxDepth] 递归深度上限，防止无限嵌套。
  /// 下载使用 [strict]，未完全展开时保留已有缓存并中止本次下载。
  static Future<List<M3u8Segment>> resolveNestedSegments(
    List<M3u8Segment> segments,
    Future<String> Function(String url) fetcher, {
    int maxDepth = 3,
    bool strict = false,
  }) async {
    if (!segments.any((s) => _isM3u8Url(s.uri))) return segments;
    if (maxDepth <= 0) {
      if (strict) throw const FormatException('M3U8 嵌套层数超限');
      return segments;
    }

    final result = <M3u8Segment>[];
    int groupOffset = 0;

    for (final seg in segments) {
      if (!_isM3u8Url(seg.uri)) {
        result.add(M3u8Segment(
          duration: seg.duration,
          uri: seg.uri,
          byteRange: seg.byteRange,
          discontinuityGroup: seg.discontinuityGroup + groupOffset,
          key: seg.key,
          map: seg.map,
        ));
        continue;
      }

      // 该 segment 的 URI 指向嵌套 m3u8，展开
      try {
        final content = await fetcher(seg.uri);
        final nested = parseMediaPlaylist(content, seg.uri);
        final resolved = await resolveNestedSegments(
          nested.segments,
          fetcher,
          maxDepth: maxDepth - 1,
          strict: strict,
        );

        if (resolved.isEmpty) {
          if (strict) throw const FormatException('嵌套 M3U8 未包含有效分片');
          continue;
        }

        final nestedBase = seg.discontinuityGroup + groupOffset;
        int maxNestedGroup = 0;
        for (final ns in resolved) {
          if (ns.discontinuityGroup > maxNestedGroup) {
            maxNestedGroup = ns.discontinuityGroup;
          }
        }

        for (final ns in resolved) {
          result.add(M3u8Segment(
            duration: ns.duration,
            uri: ns.uri,
            byteRange: ns.byteRange,
            discontinuityGroup: ns.discontinuityGroup + nestedBase,
            key: ns.key,
            map: ns.map,
          ));
        }

        // 后续 segment 的 group 需要额外偏移，避免碰撞
        groupOffset += maxNestedGroup;
      } catch (e) {
        if (strict) rethrow;
        // 获取/解析失败，保留原始 segment
        result.add(M3u8Segment(
          duration: seg.duration,
          uri: seg.uri,
          byteRange: seg.byteRange,
          discontinuityGroup: seg.discontinuityGroup + groupOffset,
          key: seg.key,
          map: seg.map,
        ));
      }
    }

    return result;
  }
}
