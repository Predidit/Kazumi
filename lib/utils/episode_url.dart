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

/// Only links known to belong to the rule at capture time follow its domain.
/// Keep external authorities and paths starting with // unambiguous.
String ruleRelativeUrl(String baseUrl, String url) {
  final base = Uri.tryParse(baseUrl);
  final link = Uri.tryParse(url);
  if (base == null ||
      !_isHttpScheme(base.scheme) ||
      base.host.isEmpty ||
      link == null ||
      link.host != base.host ||
      (link.hasScheme && !_isHttpScheme(link.scheme)) ||
      link.hasPort != base.hasPort ||
      (link.hasPort && link.port != base.port) ||
      link.path.startsWith('//')) {
    return url;
  }
  return (link.path.isEmpty ? '/' : link.path) +
      (link.hasQuery ? '?${link.query}' : '') +
      (link.hasFragment ? '#${link.fragment}' : '');
}

/// Older histories stored absolute links. Only the current rule's own host
/// and port may also have relative or opposite-scheme entries.
Set<String> ruleUrlAliases(String baseUrl, String url) {
  final full = normalizeEpisodeUrl(baseUrl, url);
  final relative = ruleRelativeUrl(baseUrl, full);
  if (relative == full) return {url};
  final uri = Uri.parse(full);
  final other = uri.replace(scheme: uri.scheme == 'https' ? 'http' : 'https');
  return {
    url,
    ruleRelativeUrl(baseUrl, url),
    relative,
    full,
    if (normalizeEpisodeUrl(baseUrl, other.toString()) == full) other.toString(),
  };
}

/// A stored absolute URL can belong to another site served by the same rule.
String episodeUrlKey(String url) {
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
  final episode = Uri.tryParse(page);
  final base = Uri.tryParse(baseUrl);
  if (old == null ||
      old.host.isEmpty ||
      (old.hasScheme && !_isHttpScheme(old.scheme)) ||
      episode == null ||
      old.authority != episode.authority ||
      base == null ||
      base.host.isEmpty ||
      !_isHttpScheme(base.scheme)) {
    return null;
  }
  final fallback = old.replace(
    scheme: base.scheme,
    userInfo: '',
    host: base.host,
    port: base.port,
  ).toString();
  // XPath normalizes the scheme before sending either request.
  final first = normalizeEpisodeUrl(baseUrl, source);
  return first == normalizeEpisodeUrl(baseUrl, fallback) ? null : fallback;
}

bool _isHttpScheme(String scheme) => scheme == 'http' || scheme == 'https';
