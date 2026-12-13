/// Resolves an episode `href` against [baseUrl] into the absolute URL stored
/// as `pageUrl` and requested for playback.
///
/// - Blank input yields ''; unresolvable input is returned trimmed.
/// - http(s) URLs on [baseUrl]'s host and port take its scheme.
/// - Empty query and fragment are dropped; the path is kept as is.
/// - Idempotent.
///
/// Compare results with [episodeUrlKey].
String normalizeEpisodeUrl(String baseUrl, String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  final rawUri = Uri.tryParse(trimmed);
  final baseUri = Uri.tryParse(baseUrl.trim());
  final hasValidBase =
      baseUri != null && baseUri.hasScheme && baseUri.host.isNotEmpty;

  Uri? resolved;
  if (rawUri != null && rawUri.hasScheme && rawUri.host.isNotEmpty) {
    resolved = rawUri;
  } else if (hasValidBase) {
    try {
      resolved = baseUri.resolve(trimmed);
    } catch (_) {
      resolved = null;
    }
  }

  if (resolved == null || resolved.host.isEmpty) {
    return trimmed;
  }

  if (hasValidBase &&
      _isHttpScheme(baseUri.scheme) &&
      _isHttpScheme(resolved.scheme) &&
      resolved.scheme != baseUri.scheme &&
      resolved.host == baseUri.host &&
      resolved.hasPort == baseUri.hasPort &&
      (!resolved.hasPort || resolved.port == baseUri.port)) {
    resolved = resolved.replace(scheme: baseUri.scheme);
  }

  final bool hasQuery = resolved.hasQuery && resolved.query.isNotEmpty;
  final bool hasFragment =
      resolved.hasFragment && resolved.fragment.isNotEmpty;

  final normalized = Uri(
    scheme: resolved.scheme,
    host: resolved.host,
    port: resolved.hasPort ? resolved.port : null,
    path: resolved.path,
    query: hasQuery ? resolved.query : null,
    fragment: hasFragment ? resolved.fragment : null,
  );

  return normalized.toString();
}

/// Only for comparisons inside a rule. Keep the original URL for requests.
/// A rule can change domains while paths, queries and fragments identify
/// distinct source entries and episodes.
String episodeUrlKey(String url) {
  final uri = Uri.tryParse(url);
  if (uri != null &&
      uri.host.isNotEmpty &&
      (_isHttpScheme(uri.scheme) || !uri.hasScheme)) {
    url =
        (uri.path.isEmpty ? '/' : uri.path) +
        (uri.hasQuery ? '?${uri.query}' : '') +
        (uri.hasFragment ? '#${uri.fragment}' : '');
  }
  // Sync may feed a stored key back into this function. A leading // must
  // not be interpreted as a new authority on that second pass.
  if (url.startsWith('//')) {
    url = url.replaceFirst(RegExp(r'^/+'), '/');
  }
  int pathEnd = url.length;
  for (final separator in const ['?', '#']) {
    final index = url.indexOf(separator);
    if (index >= 0 && index < pathEnd) pathEnd = index;
  }
  int end = pathEnd;
  while (end > 1 && url[end - 1] == '/') {
    end--;
  }
  return url.substring(0, end) + url.substring(pathEnd);
}

/// A fallback for a failed absolute XPath source on the old episode host.
/// Do not rewrite other sites, opaque API identifiers, or relative links.
String? chapterSourceFallback(String source, String page, String baseUrl) {
  final old = Uri.tryParse(source);
  final base = Uri.tryParse(baseUrl);
  if (old == null ||
      old.host.isEmpty ||
      (old.hasScheme && !_isHttpScheme(old.scheme)) ||
      old.host != Uri.tryParse(page)?.host ||
      base == null ||
      base.host.isEmpty ||
      !_isHttpScheme(base.scheme) ||
      (old.host == base.host &&
          old.port == base.port &&
          old.scheme == base.scheme)) {
    return null;
  }
  return Uri(
    scheme: base.scheme,
    host: base.host,
    port: base.hasPort ? base.port : null,
    path: old.path,
    query: old.hasQuery ? old.query : null,
    fragment: old.hasFragment ? old.fragment : null,
  ).toString();
}

bool _isHttpScheme(String scheme) => scheme == 'http' || scheme == 'https';
