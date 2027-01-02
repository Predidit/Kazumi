import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/roads/source_entry.dart';
import 'package:kazumi/utils/episode_url.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';

part 'history_module.g.dart';

class HistoryEntryKind {
  static const String online = 'online';
  static const String offline = 'offline';

  static String normalize(String value) {
    return value == offline ? offline : online;
  }

  HistoryEntryKind._();
}

typedef LegacyOfflineSlot = ({int episode, int road, DateTime? completedAt});

class PlaybackHistoryIdentity {
  const PlaybackHistoryIdentity({
    required this.bangumiItem,
    required this.pluginName,
    required this.episodeNumber,
    required this.episodeTitle,
    required this.road,
    required this.entryKind,
    this.sourceTitle = '',
    this.source = '',
    this.episodePageUrl = '',
  });

  final BangumiItem bangumiItem;
  final String pluginName;
  final int episodeNumber;
  final String episodeTitle;
  final int road;
  final String entryKind;
  final String source;
  final String sourceTitle;
  final String episodePageUrl;

  bool get canRecord =>
      pluginName.isNotEmpty &&
      episodeNumber > 0 &&
      (entryKind == HistoryEntryKind.offline ||
          (source.isNotEmpty && episodePageUrl.isNotEmpty));

  factory PlaybackHistoryIdentity.online({
    required BangumiItem bangumiItem,
    required String pluginName,
    required int episodeNumber,
    required String episodeTitle,
    required int road,
    required String onlineBangumiSrc,
    required String episodePageUrl,
    String sourceTitle = '',
  }) {
    return PlaybackHistoryIdentity(
      bangumiItem: bangumiItem,
      pluginName: pluginName,
      episodeNumber: episodeNumber,
      episodeTitle: episodeTitle,
      road: road,
      entryKind: HistoryEntryKind.online,
      source: onlineBangumiSrc,
      episodePageUrl: episodePageUrl,
      sourceTitle: sourceTitle,
    );
  }

  factory PlaybackHistoryIdentity.offline({
    required BangumiItem bangumiItem,
    required String pluginName,
    String recordKey = '',
    required int episodeNumber,
    required String episodeTitle,
    required int road,
    required String episodePageUrl,
    String sourceTitle = '',
  }) {
    return PlaybackHistoryIdentity(
      bangumiItem: bangumiItem,
      pluginName: pluginName,
      episodeNumber: episodeNumber,
      episodeTitle: episodeTitle,
      road: road,
      entryKind: HistoryEntryKind.offline,
      source: recordKey,
      episodePageUrl: episodePageUrl,
      sourceTitle: sourceTitle,
    );
  }
}

@HiveType(typeId: 1)
class History {
  @HiveField(0)
  Map<Object, Progress> progresses = {};

  @HiveField(1)
  int lastWatchEpisode;

  @HiveField(2)
  String adapterName;

  @HiveField(3)
  BangumiItem bangumiItem;

  @HiveField(4)
  DateTime lastWatchTime;

  @HiveField(5)
  String lastSrc;

  @HiveField(6, defaultValue: '')
  String lastWatchEpisodeName;

  @HiveField(7, defaultValue: HistoryEntryKind.online)
  String entryKind;

  @HiveField(8, defaultValue: '')
  String episodePageUrl;

  @HiveField(9, defaultValue: 1)
  final int identityVersion;

  @HiveField(10, defaultValue: '')
  String sourceTitle;

  // v1 combines seasons. Its last proven page migrates to a source entry;
  // remaining numeric slots are kept together as an archive.
  static const archivedIdentity = 0;
  static const legacyIdentity = 1;
  static const sourceIdentity = 2;

  bool get usesPages => identityVersion >= History.sourceIdentity;

  // Numeric v1 slots can span seasons. The last source cannot identify them.
  bool get needsEpisodeSelection =>
      !usesPages &&
      HistoryEntryKind.normalize(entryKind) == HistoryEntryKind.online;

  String get key => scopedKey(
    adapterName,
    bangumiItem,
    entryKind,
    source: lastSrc,
    identityVersion: identityVersion,
  );

  Object progressKey(int number, String page) =>
      usesPages && page.isNotEmpty ? pageSlot(page) : number;

  static String pageSlot(String page) => 'page:${episodeUrlKey(page)}';

  /// Preserve the original slot on both resume and subsequent progress writes.
  String? savedPage(String baseUrl, String page) {
    String? saved;
    int? latest;
    for (final alias in ruleUrlAliases(baseUrl, page)) {
      final time = progresses[pageSlot(alias)]?.updatedAtMs;
      if (time != null && (latest == null || time > latest)) {
        saved = alias;
        latest = time;
      }
    }
    return saved;
  }

  /// Numeric slots belong to old records or cached episodes without a page.
  static String pageForSlot(Object slot) =>
      slot is String && slot.startsWith('page:')
      ? slot.substring('page:'.length)
      : '';

  /// A later download or a different road must not inherit a v1 position.
  Progress? archivedOfflineProgress(LegacyOfflineSlot? slot) {
    if (identityVersion != archivedIdentity ||
        entryKind != HistoryEntryKind.offline ||
        slot == null) {
      return null;
    }
    final progress = progresses[slot.episode];
    if (progress == null || progress.road != slot.road) return null;
    final completed = slot.completedAt;
    if (completed != null &&
        completed.millisecondsSinceEpoch >
            progress.effectiveUpdatedAtMs(lastWatchTime)) {
      return null;
    }
    return progress;
  }

  Progress? get lastProgress =>
      progresses[progressKey(lastWatchEpisode, episodePageUrl)];
  ({String page, int road, int episode}) get resumeTarget =>
      (
        page: episodePageUrl,
        road: lastProgress?.road ?? -1,
        episode: lastWatchEpisode,
      );
  String get displayTitle => sourceTitle.isNotEmpty
      ? sourceTitle
      : (bangumiItem.nameCn.isEmpty ? bangumiItem.name : bangumiItem.nameCn);

  History(
    this.bangumiItem,
    this.lastWatchEpisode,
    this.adapterName,
    this.lastWatchTime,
    this.lastSrc,
    this.lastWatchEpisodeName, {
    this.identityVersion = History.legacyIdentity,
    this.sourceTitle = '',
    this.entryKind = HistoryEntryKind.online,
    this.episodePageUrl = '',
  });

  History copy() => History(
    bangumiItem,
    lastWatchEpisode,
    adapterName,
    lastWatchTime,
    lastSrc,
    lastWatchEpisodeName,
    entryKind: entryKind,
    episodePageUrl: episodePageUrl,
    identityVersion: identityVersion,
    sourceTitle: sourceTitle,
  )..progresses = Map.of(progresses);

  static String legacyKey(String n, BangumiItem s) => n + s.id.toString();

  static String scopedKey(
    String n,
    BangumiItem s,
    String entryKind, {
    required String source,
    required int identityVersion,
  }) {
    if (identityVersion >= History.sourceIdentity) {
      final normalizedKind = HistoryEntryKind.normalize(entryKind);
      final group = normalizedKind == HistoryEntryKind.online
          ? SourceEntry.key(s.id, n, source)
          : (SourceEntry.isKey(source) ? source : SourceEntry.key(s.id, n, ''));
      return 'v2::$normalizedKind::$group';
    }
    final key = getKey(n, s, entryKind: entryKind);
    return identityVersion == History.archivedIdentity ? 'archive::$key' : key;
  }

  static String getKey(
    String n,
    BangumiItem s, {
    String entryKind = HistoryEntryKind.online,
  }) {
    return '${legacyKey(n, s)}::${HistoryEntryKind.normalize(entryKind)}';
  }

  @override
  String toString() {
    return 'Adapter: $adapterName, anime: ${bangumiItem.name}';
  }
}

@HiveType(typeId: 2)
class Progress {
  @HiveField(0)
  int episode;

  @HiveField(1)
  int road;

  @HiveField(2)
  int _progressInMilli;

  @HiveField(3, defaultValue: 0)
  int updatedAtMs;

  Duration get progress => Duration(milliseconds: _progressInMilli);

  set progress(Duration d) => _progressInMilli = d.inMilliseconds;

  Progress(
    this.episode,
    this.road,
    this._progressInMilli, {
    this.updatedAtMs = 0,
  });

  int effectiveUpdatedAtMs(DateTime fallback) {
    return updatedAtMs > 0 ? updatedAtMs : fallback.millisecondsSinceEpoch;
  }

  @override
  String toString() {
    return 'Episode ${episode.toString()}, progress $progress';
  }
}
