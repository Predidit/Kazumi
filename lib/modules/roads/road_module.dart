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
  }) {
    if (page.isEmpty) return null;
    final key = episodeUrlKey(normalizeEpisodeUrl(baseUrl, page));
    final matches = <({int road, int episode})>[];
    for (final (road, items) in roads.indexed) {
      for (final (index, url) in items.data.take(items.identifier.length).indexed) {
        if (url.isNotEmpty && episodeUrlKey(url) == key) {
          matches.add((road: road, episode: index + 1));
        }
      }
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
