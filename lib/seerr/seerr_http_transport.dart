import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer';

import 'package:chopper/chopper.dart' as chopper;
import 'package:http/http.dart' as http;

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/network_http_config.dart';
import 'package:fladder/util/seerr_helpers.dart';
import 'package:fladder/util/seerr_http_client.dart'
    if (dart.library.js_interop) 'package:fladder/util/seerr_http_client_web.dart';

class SeerrApiException implements Exception {
  final int? statusCode;
  final String message;

  const SeerrApiException(this.message, {this.statusCode});

  @override
  String toString() => statusCode != null ? 'Seerr API ($statusCode): $message' : message;
}

class _CachedPosterEntry {
  final SeerrDashboardPosterModel poster;
  final DateTime cachedAt;

  const _CachedPosterEntry({
    required this.poster,
    required this.cachedAt,
  });
}

/// Unified, platform-agnostic HTTP transport for all Seerr API requests.
///
/// Centralizes URL validation, subpath preservation, request timeouts,
/// deterministic case-insensitive header merging, JSON validation, and a
/// bounded TTL poster cache shared across [SeerrService] and [SeerrExtendedApi].
class SeerrHttpTransport {
  SeerrHttpTransport({
    required SeerrCredentialsModel? Function() readCredentials,
    Map<String, String> Function()? readGlobalHeaders,
    http.Client? client,
    Duration requestTimeout = defaultRequestTimeout,
    Duration posterCacheTtl = defaultPosterCacheTtl,
    int maxPosterCacheEntries = defaultMaxPosterCacheEntries,
  })  : _readCredentials = readCredentials,
        _readGlobalHeaders = readGlobalHeaders ?? (() => NetworkHttpConfig.customHeaders),
        _ownsClient = client == null,
        _client = client ?? createSeerrHttpClient(),
        _requestTimeout = requestTimeout,
        _posterCacheTtl = posterCacheTtl,
        _maxPosterCacheEntries = maxPosterCacheEntries;

  static const Duration defaultRequestTimeout = Duration(seconds: 20);
  static const Duration defaultPosterCacheTtl = Duration(minutes: 5);
  static const int defaultMaxPosterCacheEntries = 200;

  final SeerrCredentialsModel? Function() _readCredentials;
  final Map<String, String> Function() _readGlobalHeaders;
  final bool _ownsClient;
  final http.Client _client;
  final Duration _requestTimeout;
  final Duration _posterCacheTtl;
  final int _maxPosterCacheEntries;

  bool _disposed = false;
  final LinkedHashMap<String, _CachedPosterEntry> _posterCache = LinkedHashMap<String, _CachedPosterEntry>();

  SeerrCredentialsModel? get credentials => _readCredentials();

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _posterCache.clear();
    if (_ownsClient) {
      _client.close();
    }
  }

  void clearPosterCache() {
    _posterCache.clear();
  }

  void invalidatePoster(SeerrMediaType type, int tmdbId) {
    _posterCache.remove(posterCacheKey(type, tmdbId));
  }

  static String posterCacheKey(SeerrMediaType type, int tmdbId) => '${type.name}_$tmdbId';

  SeerrDashboardPosterModel? getCachedPoster(SeerrMediaType type, int tmdbId) {
    final key = posterCacheKey(type, tmdbId);
    final entry = _posterCache.remove(key);
    if (entry == null) return null;
    if (DateTime.now().difference(entry.cachedAt) > _posterCacheTtl) {
      return null;
    }
    // Re-insert at tail for LRU ordering.
    _posterCache[key] = entry;
    return entry.poster;
  }

  void putCachedPoster(SeerrMediaType type, int tmdbId, SeerrDashboardPosterModel poster) {
    final key = posterCacheKey(type, tmdbId);
    _posterCache.remove(key);
    while (_posterCache.length >= _maxPosterCacheEntries && _posterCache.isNotEmpty) {
      _posterCache.remove(_posterCache.keys.first);
    }
    _posterCache[key] = _CachedPosterEntry(poster: poster, cachedAt: DateTime.now());
  }

  Uri buildUri(String path, [Map<String, String>? queryParameters]) {
    final creds = _readCredentials();
    final serverUrl = SeerrHelpers.effectiveServerUrl(creds);
    if (serverUrl.isEmpty) {
      throw const SeerrApiException('Seerr server not configured');
    }
    try {
      final uri = SeerrHelpers.buildApiUri(serverUrl, path, queryParameters);
      NetworkHttpConfig.registerServerUrl(serverUrl);
      return uri;
    } on FormatException catch (e) {
      throw SeerrApiException(e.message);
    }
  }

  Map<String, String> buildHeaders({
    bool hasBody = false,
    bool includeAuth = true,
    Map<String, String>? extraHeaders,
  }) {
    return SeerrHelpers.buildRequestHeaders(
      credentials: _readCredentials(),
      globalHeaders: _readGlobalHeaders(),
      extraHeaders: extraHeaders,
      includeAuth: includeAuth,
      hasBody: hasBody,
    );
  }

  /// Sends a raw HTTP request with timeout, validated URI, and merged headers.
  Future<http.Response> sendRaw(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Object? body,
    Map<String, String>? extraHeaders,
    bool includeAuth = true,
  }) async {
    if (_disposed) {
      throw const SeerrApiException('Seerr HTTP client has been disposed');
    }

    final uri = buildUri(path, queryParameters);
    final hasBody = body != null;
    final headers = buildHeaders(
      hasBody: hasBody,
      includeAuth: includeAuth,
      extraHeaders: extraHeaders,
    );
    final String? encodedBody;
    if (body == null) {
      encodedBody = null;
    } else if (body is String) {
      encodedBody = body;
    } else {
      encodedBody = jsonEncode(body);
    }

    try {
      final http.Response response;
      switch (method.toUpperCase()) {
        case 'GET':
          response = await _client.get(uri, headers: headers).timeout(_requestTimeout);
        case 'POST':
          response = await _client.post(uri, headers: headers, body: encodedBody).timeout(_requestTimeout);
        case 'PUT':
          response = await _client.put(uri, headers: headers, body: encodedBody).timeout(_requestTimeout);
        case 'DELETE':
          response = await _client.delete(uri, headers: headers, body: encodedBody).timeout(_requestTimeout);
        default:
          throw SeerrApiException('Unsupported HTTP method: $method');
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final preview = response.body.length <= 1500 ? response.body : '${response.body.substring(0, 1500)}…';
        log('Seerr HTTP ${response.statusCode} ${method.toUpperCase()} $uri\n$preview');
      }

      return response;
    } on SeerrApiException {
      rethrow;
    } on TimeoutException {
      throw SeerrApiException(
        'Request timed out after ${_requestTimeout.inSeconds}s (${method.toUpperCase()} ${uri.path})',
      );
    } catch (e) {
      throw SeerrApiException('Network request failed: $e');
    }
  }

  /// Sends an HTTP request and decodes a JSON body, throwing [SeerrApiException]
  /// on non-2xx responses or non-JSON payloads (such as reverse-proxy HTML login pages).
  Future<dynamic> sendJson(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Object? body,
    Map<String, String>? extraHeaders,
    bool includeAuth = true,
    bool expectJson = true,
  }) async {
    final response = await sendRaw(
      method,
      path,
      queryParameters: queryParameters,
      body: body,
      extraHeaders: extraHeaders,
      includeAuth: includeAuth,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SeerrApiException(
        extractErrorMessage(response),
        statusCode: response.statusCode,
      );
    }

    final trimmed = response.body.trim();
    if (trimmed.isEmpty) return null;

    if (!expectJson) {
      try {
        return jsonDecode(trimmed);
      } catch (_) {
        return response.body;
      }
    }

    return _decodeStrictJson(response, trimmed);
  }

  /// Sends an HTTP request and wraps the result in a Chopper [chopper.Response]
  /// so existing callers expecting `Response<T>` remain compatible while gaining
  /// strict JSON validation, timeouts, and unified header/URL security.
  ///
  /// If a 2xx response returns malformed JSON or an HTML proxy page instead of
  /// expected JSON, the returned `Response` uses a non-2xx error base (502) so
  /// `response.isSuccessful` is accurately `false`.
  Future<chopper.Response<T>> sendChopperResponse<T>(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Object? body,
    Map<String, String>? extraHeaders,
    bool includeAuth = true,
    T Function(dynamic json)? decode,
    bool allowEmptyBody = false,
  }) async {
    final response = await sendRaw(
      method,
      path,
      queryParameters: queryParameters,
      body: body,
      extraHeaders: extraHeaders,
      includeAuth: includeAuth,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      return chopper.Response<T>(
        response,
        null,
        error: extractErrorMessage(response),
      );
    }

    final trimmed = response.body.trim();
    if (trimmed.isEmpty) {
      if (allowEmptyBody || decode == null) {
        return chopper.Response<T>(response, null);
      }
      final syntheticErrorBase = http.Response(
        response.body,
        502,
        headers: response.headers,
        reasonPhrase: 'Empty response from Seerr',
        request: response.request,
      );
      return chopper.Response<T>(
        syntheticErrorBase,
        null,
        error: const SeerrApiException('Empty response from Seerr', statusCode: 502),
      );
    }

    if (decode == null) {
      try {
        final decoded = jsonDecode(trimmed);
        return chopper.Response<T>(response, decoded is T ? decoded : null);
      } catch (_) {
        return chopper.Response<T>(response, null);
      }
    }

    try {
      final decoded = _decodeStrictJson(response, trimmed);
      final parsed = decode(decoded);
      return chopper.Response<T>(response, parsed);
    } catch (e) {
      log('Seerr response parse error for ${method.toUpperCase()} $path: $e');
      final syntheticErrorBase = http.Response(
        response.body,
        502,
        headers: response.headers,
        reasonPhrase: 'Invalid response from Seerr',
        request: response.request,
      );
      return chopper.Response<T>(
        syntheticErrorBase,
        null,
        error: e is SeerrApiException ? e : SeerrApiException('Failed to parse Seerr response: $e', statusCode: 502),
      );
    }
  }

  dynamic _decodeStrictJson(http.Response response, String trimmed) {
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (contentType.contains('text/html') || _looksLikeHtml(trimmed)) {
      throw SeerrApiException(
        'Seerr returned HTML instead of JSON (check server URL or reverse-proxy authentication)',
        statusCode: response.statusCode,
      );
    }
    try {
      return jsonDecode(trimmed);
    } catch (e) {
      throw SeerrApiException(
        'Seerr returned malformed JSON: $e',
        statusCode: response.statusCode,
      );
    }
  }

  static bool _looksLikeHtml(String trimmed) {
    final lower = trimmed.length > 64 ? trimmed.substring(0, 64).toLowerCase() : trimmed.toLowerCase();
    return lower.startsWith('<!doctype html') || lower.startsWith('<html');
  }

  static String extractErrorMessage(http.Response response) {
    final raw = response.body.trim();
    if (raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final msg = decoded['message'] ?? decoded['error'];
          if (msg is String && msg.trim().isNotEmpty) {
            return msg.trim();
          }
        }
      } catch (_) {
        // Fall back to status / raw text below.
      }
      if (!_looksLikeHtml(raw) && raw.length <= 240) return raw;
    }
    final reason = response.reasonPhrase?.trim();
    if (reason != null && reason.isNotEmpty) return reason;
    return 'Request failed with HTTP ${response.statusCode}';
  }

  static Map<String, String> compactQuery(Map<String, Object?> params) {
    final result = <String, String>{};
    for (final entry in params.entries) {
      final value = entry.value;
      if (value == null) continue;
      result[entry.key] = value.toString();
    }
    return result;
  }
}
