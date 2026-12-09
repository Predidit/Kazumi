import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/storage/storage.dart';

/// Local store for per-plugin custom HTTP headers, kept outside rule JSON files.
class PluginAuthStore {
  PluginAuthStore._();

  static final PluginAuthStore instance = PluginAuthStore._();
  static const _sensitive = {'authorization', 'cookie', 'proxy-authorization'};
  static const _multiPartTlds = {
    'com.cn',
    'net.cn',
    'org.cn',
    'co.jp',
    'co.uk',
    'com.tw',
    'com.hk',
  };
  final Map<String, Map<String, String>> _memory = {};

  static int effectivePort(Uri uri) => uri.hasPort && uri.port > 0
      ? uri.port
      : (uri.scheme.toLowerCase() == 'https' ? 443 : 80);

  static bool isSameSite(String? urlA, String? urlB) {
    final a = Uri.tryParse(urlA?.trim() ?? '');
    final b = Uri.tryParse(urlB?.trim() ?? '');
    if (a == null || b == null || a.host.isEmpty || b.host.isEmpty) {
      return false;
    }
    final scheme = a.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') ||
        scheme != b.scheme.toLowerCase() ||
        effectivePort(a) != effectivePort(b)) {
      return false;
    }
    final hostA = a.host.toLowerCase(), hostB = b.host.toLowerCase();
    if (hostA == hostB) return true;
    final siteA = siteDomain(hostA);
    return siteA.isNotEmpty && siteA == siteDomain(hostB);
  }

  static String siteDomain(String host) {
    final h = host.trim().toLowerCase();
    if (h.isEmpty || h.contains(':') || RegExp(r'^[\d.]+$').hasMatch(h)) {
      return '';
    }
    final parts = h.split('.');
    if (parts.length < 2) return '';
    final lastTwo = '${parts[parts.length - 2]}.${parts.last}';
    return _multiPartTlds.contains(lastTwo)
        ? (parts.length >= 3 ? '${parts[parts.length - 3]}.$lastTwo' : '')
        : lastTwo;
  }

  static Map<String, String> normalizeHeaders(Map<String, dynamic> raw) {
    final result = <String, String>{};
    for (final e in raw.entries) {
      final k = e.key.trim(), v = e.value?.toString().trim() ?? '';
      if (k.isEmpty || v.isEmpty) continue;
      result.removeWhere((x, _) => x.toLowerCase() == k.toLowerCase());
      result[k] = v;
    }
    return result;
  }

  static String? headerValue(Map<String, String> headers, String key) {
    final lower = key.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.trim().toLowerCase() == lower && e.value.trim().isNotEmpty) {
        return e.value.trim();
      }
    }
    return null;
  }

  static Map<String, String> parseCookies(String? raw) {
    final result = <String, String>{};
    for (final part in (raw ?? '').split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      final name = part.substring(0, eq).trim();
      if (name.isNotEmpty) result[name] = part.substring(eq + 1).trim();
    }
    return result;
  }

  static String formatCookies(Map<String, String> cookies) =>
      cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  static String mergeCookies(Iterable<String?> rawCookies) =>
      formatCookies({for (final raw in rawCookies) ...parseCookies(raw)});

  static Map<String, String> filterHeadersForTarget(
    Map<String, String> headers, {
    required String? targetUrl,
    required String baseUrl,
  }) {
    if (headers.isEmpty) return {};
    final allowSensitive = isSameSite(targetUrl, baseUrl);
    return {
      for (final e in headers.entries)
        if (allowSensitive || !_sensitive.contains(e.key.trim().toLowerCase()))
          e.key: e.value,
    };
  }

  Map<String, String> getHeaders(String pluginName) {
    final key = pluginNameKey(pluginName.trim());
    if (key.isEmpty) return {};
    final box = GStorage.pluginAuth;
    if (box == null || !box.isOpen) return Map.of(_memory[key] ?? const {});
    final raw = box.get(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return normalizeHeaders(decoded.map((k, v) => MapEntry('$k', v)));
      }
    } catch (_) {}
    return {};
  }

  Future<void> saveHeaders(
    String pluginName,
    Map<String, dynamic> headers,
  ) async {
    final key = pluginNameKey(pluginName.trim());
    if (key.isEmpty) return;
    final normalized = normalizeHeaders(headers);
    final box = GStorage.pluginAuth;
    if (box == null || !box.isOpen) {
      normalized.isEmpty ? _memory.remove(key) : _memory[key] = normalized;
      return;
    }
    await (normalized.isEmpty
        ? box.delete(key)
        : box.put(key, jsonEncode(normalized)));
    await box.flush();
  }

  Future<void> clearHeaders(String pluginName) =>
      saveHeaders(pluginName, const {});

  @visibleForTesting
  void resetForTest() => _memory.clear();
}
