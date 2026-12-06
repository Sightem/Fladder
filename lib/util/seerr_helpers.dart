import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_item_models.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/fladder_config.dart';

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
    final cleanBase = serverUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    final baseUri = Uri.parse(cleanBase);
    final cleanApiPath = apiPath.replaceFirst(RegExp(r'^/+'), '');
    final basePath = baseUri.path.replaceFirst(RegExp(r'/+$'), '');
    final fullPath = '$basePath/$cleanApiPath';
    return baseUri.replace(
      path: fullPath,
      queryParameters: (queryParameters == null || queryParameters.isEmpty) ? null : queryParameters,
    );
  }

  /// Builds authentication and custom headers for Seerr REST requests.
  static Map<String, String> buildAuthHeaders(SeerrCredentialsModel? credentials) {
    final headers = <String, String>{};
    final apiKey = credentials?.apiKey.trim() ?? '';
    final cookie = credentials?.sessionCookie.trim() ?? '';

    if (apiKey.isNotEmpty) {
      headers['X-Api-Key'] = apiKey;
    } else if (cookie.isNotEmpty && cookie != seerrBrowserManagedCookie) {
      headers['Cookie'] = cookie;
    }

    final customHeaders = credentials?.customHeaders;
    if (customHeaders != null && customHeaders.isNotEmpty) {
      headers.addAll(customHeaders);
    }
    return headers;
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

  /// Builds a season status map from TV details, incorporating both mediaInfo seasons and requests
  static Map<int, SeerrMediaStatus> buildSeasonStatusMap(SeerrTvDetails details) {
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
        final requestStatus = SeerrRequestStatus.fromRaw(request.status);
        final mediaStatusFromRequest = _mediaStatusFromRequestStatus(requestStatus);
        if (mediaStatusFromRequest == null || !mediaStatusFromRequest.isKnown) continue;

        final requestSeasonNumbers = request.seasons?.whereType<int>().toList(growable: false);
        final seasonsToUpdate =
            (requestSeasonNumbers == null || requestSeasonNumbers.isEmpty) ? knownSeasonNumbers : requestSeasonNumbers;
        for (final seasonNumber in seasonsToUpdate) {
          final current = seasonStatusMap[seasonNumber];
          if (current == SeerrMediaStatus.available || current == SeerrMediaStatus.deleted) continue;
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

  /// Determines if a TV show is anime based on keywords and genres
  static bool isAnime(SeerrTvDetails details) {
    final keywordHit = details.keywords?.any((k) => (k.name ?? '').toLowerCase() == 'anime') ?? false;
    if (keywordHit) return true;
    final genreHit = details.genres
            ?.any((g) => (g.name ?? '').toLowerCase() == 'animation' || (g.name ?? '').toLowerCase() == 'anime') ??
        false;
    return genreHit;
  }
}
