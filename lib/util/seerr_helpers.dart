import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_item_models.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/fladder_config.dart';
import 'package:fladder/util/network_http_config.dart';

const String seerrBrowserManagedCookie = '__browser_managed__';

class SeerrHelpers {
  SeerrHelpers._();

  static final RegExp _multiCookieSplitPattern = RegExp(r',\s*(?=[^;,\s]+=)');

  /// Returns the effective Seerr server URL with any trailing slashes stripped.
  static String effectiveServerUrl(SeerrCredentialsModel? credentials) {
    final raw = (FladderConfig.seerrBaseUrl ?? credentials?.serverUrl ?? '').trim();
    if (raw.isEmpty) return '';
    return raw.replaceFirst(RegExp(r'/+$'), '');
  }

  /// Returns true when Seerr has a non-empty server URL and either an API key or session cookie.
  static bool isConfigured(SeerrCredentialsModel? credentials) {
    if (effectiveServerUrl(credentials).isEmpty) return false;
    final apiKey = credentials?.apiKey.trim() ?? '';
    final cookie = credentials?.sessionCookie.trim() ?? '';
    return apiKey.isNotEmpty || cookie.isNotEmpty;
  }

  /// Parses and validates a Seerr server base URL, ensuring `http` or `https`
  /// scheme, non-empty host, and stripping any query string or fragment.
  static Uri parseValidatedServerUri(String serverUrl) {
    final cleanBase = serverUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (cleanBase.isEmpty) {
      throw const FormatException('Seerr server URL is empty');
    }
    final parsed = Uri.tryParse(cleanBase);
    if (parsed == null) {
      throw FormatException('Invalid Seerr server URL: $cleanBase');
    }
    final scheme = parsed.scheme.toLowerCase();
    if ((scheme != 'http' && scheme != 'https') || parsed.host.isEmpty) {
      throw FormatException('Seerr server URL must use http or https with a valid host: $cleanBase');
    }
    return Uri(
      scheme: scheme,
      userInfo: parsed.userInfo,
      host: parsed.host,
      port: parsed.hasPort ? parsed.port : null,
      path: parsed.path.replaceFirst(RegExp(r'/+$'), ''),
    );
  }

  /// Builds a web URL under the configured Seerr server for opening items in the browser.
  static String? buildWebUrl(SeerrCredentialsModel? credentials, String path) {
    final base = effectiveServerUrl(credentials);
    if (base.isEmpty) return null;
    final cleanPath = path.replaceFirst(RegExp(r'^/+'), '');
    if (cleanPath.isEmpty) return base;
    return '$base/$cleanPath';
  }

  /// Builds a Seerr API [Uri] preserving any subpath configured on the server URL.
  static Uri buildApiUri(
    String serverUrl,
    String apiPath, [
    Map<String, String>? queryParameters,
  ]) {
    final baseUri = parseValidatedServerUri(serverUrl);
    final cleanApiPath = apiPath.replaceFirst(RegExp(r'^/+'), '');
    final basePath = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
    final fullPath = '$basePath/$cleanApiPath';
    return baseUri.replace(
      path: fullPath,
      queryParameters: (queryParameters == null || queryParameters.isEmpty) ? null : queryParameters,
    );
  }

  /// Returns only valid HTTP headers, dropping any entries with invalid names or CRLF values.
  static Map<String, String> sanitizeHeaders(Map<String, String>? rawHeaders) {
    if (rawHeaders == null || rawHeaders.isEmpty) return const <String, String>{};
    final sanitized = <String, String>{};
    for (final entry in rawHeaders.entries) {
      final key = entry.key.trim();
      final value = entry.value;
      if (NetworkHttpConfig.validateHeaderName(key) != null) continue;
      if (NetworkHttpConfig.validateHeaderValue(value) != null) continue;
      final lowerKey = key.toLowerCase();
      sanitized.removeWhere((existing, _) => existing.toLowerCase() == lowerKey);
      sanitized[key] = value;
    }
    return sanitized;
  }

  /// Builds authentication and custom headers for Seerr REST requests.
  ///
  /// Custom headers are sanitized and merged case-insensitively with Seerr's
  /// authentication headers (`X-Api-Key` / `Cookie`) taking precedence so
  /// custom headers cannot duplicate or overwrite Seerr auth credentials.
  static Map<String, String> buildAuthHeaders(SeerrCredentialsModel? credentials) {
    final customHeaders = sanitizeHeaders(credentials?.customHeaders);
    final authHeaders = _credentialAuthHeaders(credentials);
    return NetworkHttpConfig.mergeHeaders(customHeaders, authHeaders);
  }

  /// Builds the full request header map for a Seerr HTTP call with deterministic
  /// case-insensitive precedence:
  /// `globalHeaders` -> `credentials.customHeaders` -> `extraHeaders` -> `authHeaders` (if [includeAuth]).
  static Map<String, String> buildRequestHeaders({
    required SeerrCredentialsModel? credentials,
    Map<String, String>? globalHeaders,
    Map<String, String>? extraHeaders,
    bool includeAuth = true,
    bool hasBody = false,
  }) {
    var merged = <String, String>{
      'Accept': 'application/json',
      if (hasBody) 'Content-Type': 'application/json',
    };

    final cleanGlobal = sanitizeHeaders(globalHeaders);
    if (cleanGlobal.isNotEmpty) {
      merged = NetworkHttpConfig.mergeHeaders(merged, cleanGlobal);
    }

    final cleanCustom = sanitizeHeaders(credentials?.customHeaders);
    if (cleanCustom.isNotEmpty) {
      merged = NetworkHttpConfig.mergeHeaders(merged, cleanCustom);
    }

    final cleanExtra = sanitizeHeaders(extraHeaders);
    if (cleanExtra.isNotEmpty) {
      merged = NetworkHttpConfig.mergeHeaders(merged, cleanExtra);
    }

    if (includeAuth) {
      final authHeaders = _credentialAuthHeaders(credentials);
      if (authHeaders.isNotEmpty) {
        merged = NetworkHttpConfig.mergeHeaders(merged, authHeaders);
      }
    } else {
      merged.removeWhere((key, _) {
        final lower = key.toLowerCase();
        return lower == 'x-api-key' || lower == 'cookie';
      });
    }

    return merged;
  }

  static Map<String, String> _credentialAuthHeaders(SeerrCredentialsModel? credentials) {
    final apiKey = credentials?.apiKey.trim() ?? '';
    final cookie = credentials?.sessionCookie.trim() ?? '';

    if (apiKey.isNotEmpty) {
      if (NetworkHttpConfig.validateHeaderValue(apiKey) != null) {
        return const <String, String>{};
      }
      return <String, String>{'X-Api-Key': apiKey};
    }
    if (cookie.isNotEmpty && cookie != seerrBrowserManagedCookie) {
      if (NetworkHttpConfig.validateHeaderValue(cookie) != null) {
        return const <String, String>{};
      }
      return <String, String>{'Cookie': cookie};
    }
    return const <String, String>{};
  }

  /// Extracts `name=value` cookies from a single or comma-joined `Set-Cookie` header.
  static const Set<String> _cookieAttributeNames = <String>{
    'path',
    'domain',
    'expires',
    'max-age',
    'samesite',
    'priority',
    'partitioned',
    'secure',
    'httponly',
  };

  static String? extractSessionCookie(String? setCookieHeader) {
    if (setCookieHeader == null || setCookieHeader.trim().isEmpty) return null;

    final cookies = <String>[];
    for (final rawEntry in setCookieHeader.split(_multiCookieSplitPattern)) {
      final pair = rawEntry.split(';').first.trim();
      final eqIndex = pair.indexOf('=');
      if (eqIndex <= 0) continue;
      final name = pair.substring(0, eqIndex).trim().toLowerCase();
      if (_cookieAttributeNames.contains(name)) continue;
      final value = pair.substring(eqIndex + 1).trim();
      if (value.isEmpty) continue;
      cookies.add(pair);
    }

    if (cookies.isEmpty) return null;
    return cookies.join('; ');
  }

  /// Resolves a Seerr user's relative avatar path against the effective Seerr server URL.
  static SeerrUserModel? resolveUserAvatar(SeerrUserModel? user, SeerrCredentialsModel? credentials) {
    if (user == null) return null;
    final avatar = user.avatar;
    if (avatar == null || avatar.isEmpty) return user;
    final serverUrl = effectiveServerUrl(credentials);
    if (serverUrl.isEmpty) return user;
    final resolved = resolveServerUrl(path: avatar, serverUrl: serverUrl);
    if (resolved == null || resolved == avatar) return user;
    return user.copyWith(avatar: resolved);
  }

  /// Resolves user avatars on all requests within a [SeerrMediaInfo].
  static SeerrMediaInfo? resolveMediaInfoAvatars(
    SeerrMediaInfo? mediaInfo,
    SeerrCredentialsModel? credentials,
  ) {
    if (mediaInfo == null) return null;
    final requests = mediaInfo.requests;
    if (requests == null || requests.isEmpty) return mediaInfo;
    final resolvedRequests = requests
        .map((request) => resolveRequestAvatars(request, credentials))
        .toList(growable: false);
    return mediaInfo.copyWith(requests: resolvedRequests);
  }

  /// Resolves user avatars on a single [SeerrMediaRequest].
  static SeerrMediaRequest resolveRequestAvatars(
    SeerrMediaRequest request,
    SeerrCredentialsModel? credentials,
  ) {
    return SeerrMediaRequest(
      id: request.id,
      status: request.status,
      media: request.media,
      createdAt: request.createdAt,
      updatedAt: request.updatedAt,
      requestedBy: resolveUserAvatar(request.requestedBy, credentials),
      modifiedBy: resolveUserAvatar(request.modifiedBy, credentials),
      is4k: request.is4k,
      seasons: request.seasons,
      serverId: request.serverId,
      profileId: request.profileId,
      rootFolder: request.rootFolder,
    );
  }

  static int _statusPrecedence(SeerrMediaStatus status) {
    return switch (status) {
      SeerrMediaStatus.unknown => 0,
      SeerrMediaStatus.deleted => 1,
      SeerrMediaStatus.pending => 2,
      SeerrMediaStatus.processing => 3,
      SeerrMediaStatus.partiallyAvailable => 4,
      SeerrMediaStatus.available => 5,
      SeerrMediaStatus.blacklisted => 6,
    };
  }

  /// Builds a season status map from TV details, incorporating both mediaInfo seasons and requests.
  ///
  /// Only requests matching [is4k] are folded into the map, and higher-precedence
  /// statuses (e.g. `available`, `partiallyAvailable`, `processing`) are never
  /// downgraded by lower-precedence requests (e.g. `pending`).
  static Map<int, SeerrMediaStatus> buildSeasonStatusMap(
    SeerrTvDetails details, {
    bool is4k = false,
  }) {
    final Map<int, SeerrMediaStatus> seasonStatusMap = {
      for (final season in details.mediaInfo?.seasons ?? const <SeerrMediaInfoSeason>[])
        if (season.seasonNumber != null) season.seasonNumber!: SeerrMediaStatus.fromRaw(season.status),
    };

    final knownSeasonNumbers = <int>{
      ...seasonStatusMap.keys,
      ...?details.seasons?.map((season) => season.seasonNumber).whereType<int>(),
    };

    final requests = details.mediaInfo?.requests ?? const <SeerrMediaRequest>[];
    if (requests.isNotEmpty) {
      for (final request in requests) {
        if ((request.is4k ?? false) != is4k) continue;
        final requestStatus = SeerrRequestStatus.fromRaw(request.status);
        final mediaStatusFromRequest = _mediaStatusFromRequestStatus(requestStatus);
        if (mediaStatusFromRequest == null || !mediaStatusFromRequest.isKnown) continue;

        final requestSeasonNumbers = request.seasons?.whereType<int>().toList(growable: false);
        final seasonsToUpdate =
            (requestSeasonNumbers == null || requestSeasonNumbers.isEmpty) ? knownSeasonNumbers : requestSeasonNumbers;
        for (final seasonNumber in seasonsToUpdate) {
          final current = seasonStatusMap[seasonNumber];
          if (current == SeerrMediaStatus.deleted || current == SeerrMediaStatus.blacklisted) continue;
          if (current != null && _statusPrecedence(current) >= _statusPrecedence(mediaStatusFromRequest)) {
            continue;
          }
          seasonStatusMap[seasonNumber] = mediaStatusFromRequest;
        }
      }
    }

    return seasonStatusMap;
  }

  static SeerrMediaStatus? _mediaStatusFromRequestStatus(SeerrRequestStatus status) {
    switch (status) {
      case SeerrRequestStatus.pending:
        return SeerrMediaStatus.pending;
      case SeerrRequestStatus.approved:
        return SeerrMediaStatus.processing;
      case SeerrRequestStatus.completed:
        return SeerrMediaStatus.available;
      case SeerrRequestStatus.declined:
      case SeerrRequestStatus.failed:
      case SeerrRequestStatus.unknown:
        return null;
    }
  }

  /// Extracts the content rating for the user's region, with US fallback
  static String? extractContentRating(List<SeerrContentRating>? contentRatings, String userRegion) {
    if (contentRatings == null || contentRatings.isEmpty) return null;

    final userRegionUpper = userRegion.toUpperCase();
    String? usFallback;
    String? anyFallback;

    for (final rating in contentRatings) {
      final countryCode = (rating.countryCode ?? '').toUpperCase();
      final ratingValue = rating.rating;

      if (ratingValue == null || ratingValue.isEmpty) continue;

      if (countryCode == userRegionUpper) {
        return ratingValue;
      }

      if (usFallback == null && countryCode == 'US') {
        usFallback = ratingValue;
      }

      anyFallback ??= ratingValue;
    }

    return usFallback ?? anyFallback;
  }

  /// TMDB keyword ID for "anime" (matches Overseerr/Jellyseerr/Seerr server logic).
  static const int _tmdbAnimeKeywordId = 210024;

  /// Determines if a TV show is anime based on TMDB anime keyword (ID 210024 / "anime")
  /// or explicit "anime" genre, avoiding false positives on general Western animation.
  static bool isAnime(SeerrTvDetails details) {
    final keywordHit = details.keywords?.any(
          (k) => k.id == _tmdbAnimeKeywordId || (k.name ?? '').trim().toLowerCase() == 'anime',
        ) ??
        false;
    if (keywordHit) return true;
    final genreHit = details.genres?.any((g) => (g.name ?? '').trim().toLowerCase() == 'anime') ?? false;
    return genreHit;
  }
}
