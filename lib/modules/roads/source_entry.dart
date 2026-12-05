import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Identity of the rule search result, shared by playback and downloads.
abstract final class SourceEntry {
  static String key(int bangumiId, String pluginName, String src) {
    final identity = jsonEncode([bangumiId, pluginName, src]);
    return 'source-${sha256.convert(utf8.encode(identity))}';
  }

  static final _pattern = RegExp(r'^source-[0-9a-f]{64}$');
  static bool isKey(String value) => _pattern.hasMatch(value);
}
