import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';

final _seriesNumber = RegExp(r'^第0*([1-9][0-9]*)(集|话)$');

String _label(String value) {
  final compact = value.replaceAll(RegExp(r'\s+'), '');
  final match = _seriesNumber.firstMatch(compact);
  return match == null ? compact : '第${match[1]}${match[2]}';
}

int initialOnlineRoad(
  List<Road> roads, {
  required String baseUrl,
  required int road,
  required int episode,
  required bool hasProgress,
  String? testedPage,
}) {
  // A fresh hint applies only to the exact first episode page, never an
  // index from a previous listing or a signed media URL from the resolver.
  if (testedPage != null &&
      testedPage.isNotEmpty &&
      road == 0 &&
      episode == 1 &&
      !hasProgress) {
    final match = roads.indexWhere(
      (r) =>
          r.data.isNotEmpty &&
          normalizeEpisodeUrl(baseUrl, r.data.first) == testedPage,
    );
    if (match >= 0) return match;
  }
  return road;
}

/// Both the list position and the label must identify the same episode.
/// A different translation, a duplicate label, or a reordered season is
/// ambiguous. Leave those choices to the viewer.
int? alternateRoad(
  List<Road> roads, {
  required String baseUrl,
  required int road,
  required int episode,
}) {
  if (road < 0 || road >= roads.length || episode < 1) return null;
  final index = episode - 1;
  bool containsEpisode(Road row) =>
      index < row.data.length &&
      index < row.identifier.length &&
      row.data[index].trim().isNotEmpty;
  bool unique(Road row, String title) =>
      row.identifier.where((s) => _label(s) == title).length == 1;
  final first = roads[road];
  if (!containsEpisode(first)) return null;
  final title = _label(first.identifier[index]);
  if (title.isEmpty || !unique(first, title)) return null;
  final original = episodeUrlKey(
    normalizeEpisodeUrl(baseUrl, first.data[index]),
  );
  for (var step = 1; step < roads.length; step++) {
    final candidate = (road + step) % roads.length;
    final row = roads[candidate];
    if (!containsEpisode(row) ||
        _label(row.identifier[index]) != title ||
        !unique(row, title)) {
      continue;
    }
    final url = normalizeEpisodeUrl(baseUrl, row.data[index]);
    final uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        episodeUrlKey(url) != original) {
      return candidate;
    }
  }
  return null;
}

/// Probe one alternative for the same episode on a resolution timeout or
/// playback failure. Never retry cancellations or a failed second attempt.
Future<T> resolveWithRoadFallback<T>({
  required List<Road> roads,
  required String baseUrl,
  required int road,
  required int episode,
  required bool Function() isActive,
  required Future<T> Function(int) resolve,
}) async {
  if (!isActive()) throw const VideoSourceCancelledException();
  try {
    return await resolve(road);
  } catch (error) {
    if (error is! VideoSourceTimeoutException &&
        error is! PlaybackOpenException) {
      rethrow;
    }
    if (!isActive()) throw const VideoSourceCancelledException();
    final next = alternateRoad(
      roads,
      baseUrl: baseUrl,
      road: road,
      episode: episode,
    );
    if (next == null) rethrow;
    return resolve(next);
  }
}
