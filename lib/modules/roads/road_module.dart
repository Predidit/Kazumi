import 'package:kazumi/utils/episode_url.dart';

class Road {
  String name;
  List<String> data;
  List<String> identifier;

  /// Prefer the saved road. Ambiguous pages require a fresh selection.
  static ({int road, int episode})? locatePage(
    List<Road> roads,
    String page,
    int preferredRoad, {
    String baseUrl = '',
    int? preferredEpisode,
    bool fallbackToFirst = false,
  }) {
    if (page.isEmpty) return null;
    final saved = normalizeEpisodeUrl(baseUrl, page);
    final key = episodeUrlKey(saved);
    final matches = <({int road, int episode})>[];
    for (final (road, items) in roads.indexed) {
      for (final (index, url) in items.data.take(items.identifier.length).indexed) {
        if (url.isNotEmpty && episodeUrlKey(url) == key) {
          // An old index can break a tie only when its page still matches.
          if (road == preferredRoad && index + 1 == preferredEpisode) {
            return (road: road, episode: index + 1);
          }
          matches.add((road: road, episode: index + 1));
        }
      }
    }
    // A foreign or former host may still have the saved episode.
    if (matches.isEmpty &&
        fallbackToFirst &&
        ruleRelativeUrl(baseUrl, saved) != saved &&
        roads.isNotEmpty &&
        roads.first.identifier.isNotEmpty &&
        roads.first.data.firstOrNull?.isNotEmpty == true) {
      return (road: 0, episode: 1);
    }
    return matches.where((match) => match.road == preferredRoad).singleOrNull ??
        matches.singleOrNull;
  }

  Road({
    required this.name,
    required this.data,
    required this.identifier,
  });
}
