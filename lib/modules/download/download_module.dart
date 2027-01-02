import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:hive_ce/hive.dart';

import 'package:kazumi/modules/roads/source_entry.dart';
import 'package:path/path.dart' as path;

part 'download_module.g.dart';

@HiveType(typeId: 7)
class DownloadRecord {
  @HiveField(0)
  int bangumiId;

  @HiveField(1)
  String bangumiName;

  @HiveField(2)
  String bangumiCover;

  @HiveField(3)
  String pluginName;

  @HiveField(4)
  Map<int, DownloadEpisode> episodes;

  @HiveField(5)
  DateTime createdAt;

  @HiveField(6)
  final String? sourceId;

  @HiveField(7, defaultValue: '')
  final String sourceTitle;

  String get key => keyFor(bangumiId, pluginName, sourceId);
  String get displayName => sourceTitle.isEmpty ? bangumiName : sourceTitle;

  static bool isSourceKey(String key) => SourceEntry.isKey(key);

  static String keyFor(int bangumiId, String pluginName, String? sourceId) {
    if (sourceId == null) return '${pluginName}_$bangumiId';
    return SourceEntry.key(bangumiId, pluginName, sourceId);
  }

  /// Different pages on different roads can have the same display number.
  int availableEpisodeId(int episodeNumber) {
    var id = episodeNumber;
    while (episodes.containsKey(id)) {
      id++;
    }
    return id;
  }

  List<DownloadEpisode> get completedEpisodes =>
      episodes.values
          .where((episode) => episode.status == DownloadStatus.completed)
          .toList()
        ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));

  DownloadRecord(
    this.bangumiId,
    this.bangumiName,
    this.bangumiCover,
    this.pluginName,
    this.episodes,
    this.createdAt, {
    this.sourceId,
    this.sourceTitle = '',
  });
}

@HiveType(typeId: 8)
class DownloadEpisode {
  @HiveField(0)
  int episodeNumber;

  @HiveField(1)
  String episodeName;

  @HiveField(2)
  int road;

  /// 0=pending 1=resolving 2=downloading 3=completed 4=failed 5=paused
  @HiveField(3)
  int status;

  @HiveField(4)
  double progressPercent;

  @HiveField(5)
  int totalSegments;

  @HiveField(6)
  int downloadedSegments;

  @HiveField(7)
  String localM3u8Path;

  @HiveField(8)
  String downloadDirectory;

  @HiveField(9)
  String networkM3u8Url;

  @HiveField(10)
  DateTime? completedAt;

  @HiveField(11, defaultValue: '')
  String errorMessage;

  @HiveField(12, defaultValue: 0)
  int totalBytes;

  @HiveField(13, defaultValue: '')
  String episodePageUrl;

  /// 缓存的弹幕数据 (JSON 字符串格式)
  @HiveField(14, defaultValue: '')
  String danmakuData;

  /// DanDanPlay 番剧 ID (用于弹幕查询缓存)
  @HiveField(15, defaultValue: 0)
  int danDanBangumiID;

  @HiveField(16)
  final int? storageId;

  int get id => storageId ?? episodeNumber;

  String relativeDirectory(
    String recordKey,
    int bangumiId,
    String pluginName, {
    int? legacyNumber,
  }) {
    if (recordKey == DownloadRecord.keyFor(bangumiId, pluginName, null)) {
      return path.join('${bangumiId}_$pluginName', '${legacyNumber ?? id}');
    }
    return path.join(
      recordKey,
      sha256.convert(utf8.encode(episodePageUrl)).toString().substring(0, 32),
    );
  }

  DownloadEpisode(
    this.episodeNumber,
    this.episodeName,
    this.road,
    this.status,
    this.progressPercent,
    this.totalSegments,
    this.downloadedSegments,
    this.localM3u8Path,
    this.downloadDirectory,
    this.networkM3u8Url,
    this.completedAt,
    this.errorMessage,
    this.totalBytes,
    this.episodePageUrl, {
    this.storageId,
    this.danmakuData = '',
    this.danDanBangumiID = 0,
  });
}

class DownloadStatus {
  static const int pending = 0;
  static const int resolving = 1;
  static const int downloading = 2;
  static const int completed = 3;
  static const int failed = 4;
  static const int paused = 5;

  static bool isActive(int status) =>
      status == pending || status == resolving || status == downloading;
}
