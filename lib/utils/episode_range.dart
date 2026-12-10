/// Returns the episode numbers from [start] to [end], both inclusive.
List<int> episodeRange(int start, int end) {
  final result = <int>[];
  for (var i = start; i <= end; i++) {
    result.add(i);
  }
  return result;
}

/// Parses the episode number from a title such as "EP12".
int parseEpisodeNumber(String title) {
  final match = RegExp(r'\d+').firstMatch(title);
  return int.parse(match!.group(0)!);
}
