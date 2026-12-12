import 'package:kazumi/utils/episode_url.dart';

class Road {
  String name;
  List<String> data;
  List<String> identifier;

  /// Prefer the saved road. Ambiguous pages require a fresh selection.
  static ({int road, int episode})? locatePage(
    List<Road> roads,
    String page,
    int preferredRoad,
  ) {
    if (page.isEmpty) return null;
    final key = episodeUrlKey(page);
    final matches = <({int road, int episode})>[];
    for (var road = 0; road < roads.length; road++) {
      final items = roads[road];
      for (
        var i = 0;
        i < items.data.length && i < items.identifier.length;
        i++
      ) {
        if (items.data[i].isNotEmpty && episodeUrlKey(items.data[i]) == key) {
          matches.add((road: road, episode: i + 1));
        }
      }
    }
    final preferred = matches.where((match) => match.road == preferredRoad);
    if (preferred.length == 1) return preferred.single;
    return matches.length == 1 ? matches.single : null;
  }

  Road({
    required this.name,
    required this.data,
    required this.identifier,
  });
}
