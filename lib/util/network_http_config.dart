/// Runtime network configuration shared across Riverpod providers and
/// standalone HTTP clients (such as image caching and connection probes).
class NetworkHttpConfig {
  NetworkHttpConfig._();

  static bool allowSelfSignedCerts = false;
  static Map<String, String> customHeaders = const <String, String>{};
  static final Set<String> _registeredOrigins = <String>{};

  static final RegExp _invalidHeaderNameChars = RegExp(r'[\s:\r\n]');

  /// Computes a normalized `scheme://host:port` key for [url], or `null` when
  /// [url] does not specify a valid HTTP(S) origin.
  static String? originKeyForUrl(String? url) {
    if (url == null) return null;
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    final port = uri.hasPort
        ? uri.port
        : switch (scheme) {
            'https' => 443,
            'http' => 80,
            _ => 0,
          };
    return '$scheme://${uri.host.toLowerCase()}:$port';
  }

  /// Registers [url]'s origin so image and asset requests targeting configured
  /// Jellyfin/Seerr servers receive [customHeaders] without leaking them to
  /// third-party domains.
  static void registerServerUrl(String? url) {
    final key = originKeyForUrl(url);
    if (key != null) {
      _registeredOrigins.add(key);
    }
  }

  /// Whether [uri] matches a registered Jellyfin or Seerr server origin.
  static bool isRegisteredOrigin(Uri uri) {
    final key = originKeyForUrl(uri.toString());
    return key != null && _registeredOrigins.contains(key);
  }

  /// Returns [customHeaders] when [uri] targets a registered server origin.
  static Map<String, String> headersForUri(Uri? uri) {
    if (uri == null || customHeaders.isEmpty || !isRegisteredOrigin(uri)) {
      return const <String, String>{};
    }
    return customHeaders;
  }

  /// Clears registered server origins (intended for unit tests).
  static void clearRegisteredOriginsForTesting() {
    _registeredOrigins.clear();
  }

  /// Merges [extraHeaders] onto [baseHeaders] case-insensitively, letting
  /// [extraHeaders] replace matching keys in [baseHeaders].
  static Map<String, String> mergeHeaders(
    Map<String, String> baseHeaders,
    Map<String, String> extraHeaders,
  ) {
    if (extraHeaders.isEmpty) return Map<String, String>.from(baseHeaders);
    final merged = Map<String, String>.from(baseHeaders);
    for (final entry in extraHeaders.entries) {
      final lowerKey = entry.key.toLowerCase();
      merged.removeWhere((existingKey, _) => existingKey.toLowerCase() == lowerKey);
      merged[entry.key] = entry.value;
    }
    return merged;
  }

  /// Merges [customHeaders] with Jellyfin's `MediaBrowser` authorization header.
  ///
  /// When [customHeaders] sets `Authorization` for a reverse proxy (e.g. Basic
  /// or Bearer proxy auth), Jellyfin's `MediaBrowser` credentials are preserved
  /// under `X-Emby-Authorization` unless explicitly overridden.
  static Map<String, String> mergeJellyfinAuthHeaders({
    required Map<String, String> jellyfinAuthHeaders,
    required Map<String, String> customHeaders,
  }) {
    if (customHeaders.isEmpty) return Map<String, String>.from(jellyfinAuthHeaders);
    final hasCustomAuth = customHeaders.keys.any((k) => k.toLowerCase() == 'authorization');
    final hasCustomEmbyAuth = customHeaders.keys.any((k) => k.toLowerCase() == 'x-emby-authorization');

    final adjustedBase = Map<String, String>.from(jellyfinAuthHeaders);
    if (hasCustomAuth && !hasCustomEmbyAuth) {
      for (final entry in jellyfinAuthHeaders.entries) {
        if (entry.key.toLowerCase() == 'authorization') {
          adjustedBase['X-Emby-Authorization'] = entry.value;
          break;
        }
      }
    }

    return mergeHeaders(adjustedBase, customHeaders);
  }

  /// Validates an HTTP header name; returns an error message or `null`.
  static String? validateHeaderName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return 'Header name cannot be empty.';
    if (_invalidHeaderNameChars.hasMatch(trimmed)) {
      return 'Header name cannot contain spaces, colons, or newlines.';
    }
    return null;
  }

  /// Validates an HTTP header value; returns an error message or `null`.
  static String? validateHeaderValue(String value) {
    if (value.contains('\r') || value.contains('\n')) {
      return 'Header value cannot contain newline characters.';
    }
    return null;
  }

  /// Heuristic for pre-selecting value masking on sensitive header names.
  static bool looksLikeSecretHeaderKey(String key) {
    final lower = key.toLowerCase();
    return lower.contains('secret') ||
        lower.contains('token') ||
        lower.contains('auth') ||
        lower.contains('key') ||
        lower.contains('cookie') ||
        lower.contains('password') ||
        lower.contains('credential');
  }

  /// Returns a masked representation of [value] for UI display.
  static String maskHeaderValue(String value) {
    final count = value.length.clamp(6, 12);
    return '•' * count;
  }
}
