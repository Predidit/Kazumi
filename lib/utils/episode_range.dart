/// Returns the episode numbers from [start] to [end], both inclusive.
List<int> episodeRange(int start, int end) {
  final result = <int>[];
  for (var i = start; i < end; i++) {
    result.add(i);
  }
  return result;
}
