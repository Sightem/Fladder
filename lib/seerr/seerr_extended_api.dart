import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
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

class SeerrExtendedApi {
  SeerrExtendedApi({
    required SeerrCredentialsModel? Function() readCredentials,
    http.Client? client,
  })  : _readCredentials = readCredentials,
        _ownsClient = client == null,
        _client = client ?? createSeerrHttpClient();

  static const Duration _requestTimeout = Duration(seconds: 20);

  final SeerrCredentialsModel? Function() _readCredentials;
  final bool _ownsClient;
  final http.Client _client;
  final Map<String, SeerrDashboardPosterModel> _posterCache = <String, SeerrDashboardPosterModel>{};

  void dispose() {
    _posterCache.clear();
    if (_ownsClient) {
      _client.close();
    }
  }

  void clearCache() {
    _posterCache.clear();
  }

  Uri _buildUri(String path, [Map<String, String>? queryParameters]) {
    final credentials = _readCredentials();
    final serverUrl = SeerrHelpers.effectiveServerUrl(credentials);
    if (serverUrl.isEmpty) {
      throw const SeerrApiException('Seerr server not configured');
    }
    NetworkHttpConfig.registerServerUrl(serverUrl);
    return SeerrHelpers.buildApiUri(serverUrl, path, queryParameters);
  }

  Map<String, String> _headers({bool hasBody = false}) {
    final credentials = _readCredentials();
    final baseHeaders = <String, String>{
      'Accept': 'application/json',
      if (hasBody) 'Content-Type': 'application/json',
      ...SeerrHelpers.buildAuthHeaders(credentials),
    };
    return NetworkHttpConfig.mergeHeaders(NetworkHttpConfig.customHeaders, baseHeaders);
  }

  Future<dynamic> _sendJson(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Map<String, dynamic>? body,
  }) async {
    final uri = _buildUri(path, queryParameters);
    final headers = _headers(hasBody: body != null);
    final encodedBody = body != null ? jsonEncode(body) : null;

    final http.Response response;
    switch (method) {
      case 'GET':
        response = await _client.get(uri, headers: headers).timeout(_requestTimeout);
      case 'POST':
        response = await _client.post(uri, headers: headers, body: encodedBody).timeout(_requestTimeout);
      case 'DELETE':
        response = await _client.delete(uri, headers: headers, body: encodedBody).timeout(_requestTimeout);
      default:
        throw SeerrApiException('Unsupported HTTP method: $method');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SeerrApiException(
        _extractErrorMessage(response),
        statusCode: response.statusCode,
      );
    }

    if (response.body.trim().isEmpty) return null;
    try {
      return jsonDecode(response.body);
    } catch (_) {
      return response.body;
    }
  }

  String _extractErrorMessage(http.Response response) {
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
      if (raw.length <= 240) return raw;
    }
    final reason = response.reasonPhrase?.trim();
    if (reason != null && reason.isNotEmpty) return reason;
    return 'Request failed with HTTP ${response.statusCode}';
  }

  Map<String, dynamic> _requireJsonMap(dynamic decoded, String endpoint) {
    if (decoded is Map<String, dynamic>) return decoded;
    throw SeerrApiException('Unexpected response from $endpoint');
  }

  SeerrIssue _resolveIssueAvatars(SeerrIssue issue) {
    final creds = _readCredentials();
    return issue.copyWith(
      createdBy: SeerrHelpers.resolveUserAvatar(issue.createdBy, creds),
      modifiedBy: SeerrHelpers.resolveUserAvatar(issue.modifiedBy, creds),
      comments: issue.comments
          .map(
            (SeerrIssueComment comment) => SeerrIssueComment(
              id: comment.id,
              message: comment.message,
              createdAt: comment.createdAt,
              updatedAt: comment.updatedAt,
              user: SeerrHelpers.resolveUserAvatar(comment.user, creds),
            ),
          )
          .toList(growable: false),
    );
  }

  SeerrMediaRequest _resolveRequestAvatars(SeerrMediaRequest request) {
    final creds = _readCredentials();
    return SeerrMediaRequest(
      id: request.id,
      status: request.status,
      media: request.media,
      createdAt: request.createdAt,
      updatedAt: request.updatedAt,
      requestedBy: SeerrHelpers.resolveUserAvatar(request.requestedBy, creds),
      modifiedBy: SeerrHelpers.resolveUserAvatar(request.modifiedBy, creds),
      is4k: request.is4k,
      seasons: request.seasons,
      serverId: request.serverId,
      profileId: request.profileId,
      rootFolder: request.rootFolder,
    );
  }

  // ---- Issues API ----

  Future<SeerrIssuesResponse> getIssues({
    int take = 20,
    int skip = 0,
    String filter = 'all',
    String sort = 'added',
  }) async {
    final data = await _sendJson(
      'GET',
      '/api/v1/issue',
      queryParameters: <String, String>{
        'take': take.toString(),
        'skip': skip.toString(),
        'filter': filter,
        'sort': sort,
      },
    );
    final parsed = SeerrIssuesResponse.fromJson(_requireJsonMap(data, '/api/v1/issue'));
    return SeerrIssuesResponse(
      pageInfo: parsed.pageInfo,
      results: parsed.results.map(_resolveIssueAvatars).toList(growable: false),
    );
  }

  Future<SeerrIssueCount> getIssueCount() async {
    final data = await _sendJson('GET', '/api/v1/issue/count');
    return SeerrIssueCount.fromJson(_requireJsonMap(data, '/api/v1/issue/count'));
  }

  Future<SeerrIssue> getIssue(int issueId) async {
    final data = await _sendJson('GET', '/api/v1/issue/$issueId');
    return _resolveIssueAvatars(SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue/$issueId')));
  }

  Future<SeerrIssue> createIssue({
    required int mediaId,
    required SeerrIssueType issueType,
    required String message,
    int problemSeason = 0,
    int problemEpisode = 0,
  }) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/issue',
      body: <String, dynamic>{
        'mediaId': mediaId,
        'issueType': issueType.value,
        'message': message.trim(),
        'problemSeason': problemSeason < 0 ? 0 : problemSeason,
        'problemEpisode': problemEpisode < 0 ? 0 : problemEpisode,
      },
    );
    return _resolveIssueAvatars(SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue')));
  }

  Future<SeerrIssue> addIssueComment({
    required int issueId,
    required String message,
  }) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/issue/$issueId/comment',
      body: <String, dynamic>{
        'message': message.trim(),
      },
    );
    return _resolveIssueAvatars(SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue/$issueId/comment')));
  }

  Future<SeerrIssue> updateIssueStatus({
    required int issueId,
    required SeerrIssueStatus status,
  }) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/issue/$issueId/${status.apiStatusPath}',
      body: const <String, dynamic>{},
    );
    return _resolveIssueAvatars(
      SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue/$issueId/${status.apiStatusPath}')),
    );
  }

  Future<void> deleteIssue(int issueId) async {
    await _sendJson('DELETE', '/api/v1/issue/$issueId');
  }

  // ---- Requests API ----

  Future<SeerrRequestsResponse> getRequests({
    int take = 20,
    int skip = 0,
    String filter = 'all',
    String sort = 'added',
    String sortDirection = 'desc',
    int? requestedBy,
  }) async {
    final query = <String, String>{
      'take': take.toString(),
      'skip': skip.toString(),
      'filter': filter,
      'sort': sort,
      'sortDirection': sortDirection,
      if (requestedBy != null) 'requestedBy': requestedBy.toString(),
    };
    final data = await _sendJson('GET', '/api/v1/request', queryParameters: query);
    final parsed = SeerrRequestsResponse.fromJson(_requireJsonMap(data, '/api/v1/request'));
    return SeerrRequestsResponse(
      pageInfo: parsed.pageInfo,
      results: parsed.results?.map(_resolveRequestAvatars).toList(growable: false),
    );
  }

  Future<SeerrRequestCount> getRequestCount() async {
    final data = await _sendJson('GET', '/api/v1/request/count');
    return SeerrRequestCount.fromJson(_requireJsonMap(data, '/api/v1/request/count'));
  }

  Future<SeerrMediaRequest> approveRequest(int requestId) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/request/$requestId/approve',
      body: const <String, dynamic>{},
    );
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/approve')),
    );
  }

  Future<SeerrMediaRequest> declineRequest(int requestId) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/request/$requestId/decline',
      body: const <String, dynamic>{},
    );
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/decline')),
    );
  }

  Future<SeerrMediaRequest> retryRequest(int requestId) async {
    final data = await _sendJson(
      'POST',
      '/api/v1/request/$requestId/retry',
      body: const <String, dynamic>{},
    );
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/retry')),
    );
  }

  Future<void> deleteRequest(int requestId) async {
    await _sendJson('DELETE', '/api/v1/request/$requestId');
  }

  // ---- Watchlist API ----

  Future<List<SeerrDashboardPosterModel>> getWatchlist({int page = 1}) async {
    final data = await _sendJson(
      'GET',
      '/api/v1/discover/watchlist',
      queryParameters: <String, String>{'page': page.toString()},
    );
    final parsed = SeerrWatchlistResponse.fromJson(_requireJsonMap(data, '/api/v1/discover/watchlist'));
    return parsed.results.map((SeerrWatchlistItem item) => item.toPosterModel()).toList(growable: false);
  }

  Future<void> addToWatchlist({
    required int tmdbId,
    required SeerrMediaType mediaType,
    String? title,
  }) async {
    await _sendJson(
      'POST',
      '/api/v1/watchlist',
      body: <String, dynamic>{
        'tmdbId': tmdbId,
        'mediaType': mediaType == SeerrMediaType.tvshow ? 'tv' : 'movie',
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      },
    );
  }

  Future<void> removeFromWatchlist(int tmdbId) async {
    await _sendJson('DELETE', '/api/v1/watchlist/$tmdbId');
  }

  // ---- Media Details & Poster Resolution ----

  Future<SeerrMovieDetails?> getMovieDetails(int tmdbId) async {
    final data = await _sendJson('GET', '/api/v1/movie/$tmdbId');
    if (data is! Map<String, dynamic>) return null;
    return SeerrMovieDetails.fromJson(data);
  }

  Future<SeerrTvDetails?> getTvDetails(int tvId) async {
    final data = await _sendJson('GET', '/api/v1/tv/$tvId');
    if (data is! Map<String, dynamic>) return null;
    return SeerrTvDetails.fromJson(data);
  }

  Future<SeerrDiscoverResponse?> searchMedia(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return null;
    final data = await _sendJson(
      'GET',
      '/api/v1/search',
      queryParameters: <String, String>{
        'query': query.trim(),
        'page': page.toString(),
      },
    );
    if (data is! Map<String, dynamic>) return null;
    return SeerrDiscoverResponse.fromJson(data);
  }

  Future<SeerrDashboardPosterModel?> resolveMediaPoster(SeerrMedia? media) async {
    final tmdbId = media?.tmdbId;
    if (media == null || tmdbId == null) return null;

    final rawType = media.mediaType?.toLowerCase();
    final isTv = rawType == 'tv' || rawType == 'tvshow' || (rawType == null && media.tvdbId != null);
    final mediaType = isTv ? SeerrMediaType.tvshow : SeerrMediaType.movie;
    final cacheKey = '${mediaType.name}_$tmdbId';

    final cached = _posterCache[cacheKey];
    if (cached != null) return cached;

    try {
      if (isTv) {
        final details = await getTvDetails(tmdbId);
        if (details == null) return null;
        final posterUrl = details.posterUrl;
        final backdropUrl = details.backdropUrl;
        final keyPrefix = 'tmdb_tv_$tmdbId';
        final releaseYear =
            (details.firstAirDate?.isNotEmpty ?? false) ? details.firstAirDate!.split('-').first : null;
        final poster = SeerrDashboardPosterModel(
          id: 'tmdb:tv:$tmdbId',
          type: SeerrMediaType.tvshow,
          tmdbId: tmdbId,
          jellyfinItemId: details.mediaInfo?.primaryJellyfinMediaId,
          title: details.name ?? details.originalName ?? 'TV #$tmdbId',
          overview: details.overview ?? '',
          images: ImagesData(
            primary: posterUrl != null ? ImageData(path: posterUrl, key: '${keyPrefix}_primary') : null,
            backDrop: backdropUrl != null ? [ImageData(path: backdropUrl, key: '${keyPrefix}_backdrop')] : null,
          ),
          mediaStatus: details.mediaInfo?.mediaStatus ?? SeerrMediaStatus.unknown,
          seasons: details.seasons,
          seasonStatuses: SeerrHelpers.buildSeasonStatusMap(details),
          mediaInfo: details.mediaInfo,
          releaseYear: releaseYear,
        );
        _posterCache[cacheKey] = poster;
        return poster;
      } else {
        final details = await getMovieDetails(tmdbId);
        if (details == null) return null;
        final posterUrl = details.posterUrl;
        final backdropUrl = details.backdropUrl;
        final keyPrefix = 'tmdb_movie_$tmdbId';
        final releaseYear =
            (details.releaseDate?.isNotEmpty ?? false) ? details.releaseDate!.split('-').first : null;
        final poster = SeerrDashboardPosterModel(
          id: 'tmdb:movie:$tmdbId',
          type: SeerrMediaType.movie,
          tmdbId: tmdbId,
          jellyfinItemId: details.mediaInfo?.primaryJellyfinMediaId,
          title: details.title ?? details.originalTitle ?? 'Movie #$tmdbId',
          overview: details.overview ?? '',
          images: ImagesData(
            primary: posterUrl != null ? ImageData(path: posterUrl, key: '${keyPrefix}_primary') : null,
            backDrop: backdropUrl != null ? [ImageData(path: backdropUrl, key: '${keyPrefix}_backdrop')] : null,
          ),
          mediaStatus: details.mediaInfo?.mediaStatus ?? SeerrMediaStatus.unknown,
          mediaInfo: details.mediaInfo,
          releaseYear: releaseYear,
        );
        _posterCache[cacheKey] = poster;
        return poster;
      }
    } catch (_) {
      return null;
    }
  }
}
