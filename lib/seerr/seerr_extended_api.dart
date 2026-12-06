import 'package:http/http.dart' as http;

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/seerr/seerr_http_transport.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

export 'package:fladder/seerr/seerr_http_transport.dart' show SeerrApiException;

class SeerrExtendedApi {
  SeerrExtendedApi({
    required SeerrCredentialsModel? Function() readCredentials,
    Map<String, String> Function()? readGlobalHeaders,
    http.Client? client,
    SeerrHttpTransport? transport,
  })  : _ownsTransport = transport == null,
        _transport = transport ??
            SeerrHttpTransport(
              readCredentials: readCredentials,
              readGlobalHeaders: readGlobalHeaders,
              client: client,
            );

  final bool _ownsTransport;
  final SeerrHttpTransport _transport;

  void dispose() {
    if (_ownsTransport) {
      _transport.dispose();
    }
  }

  void clearCache() {
    _transport.clearPosterCache();
  }

  Map<String, dynamic> _requireJsonMap(dynamic decoded, String endpoint) {
    if (decoded is Map<String, dynamic>) return decoded;
    throw SeerrApiException('Unexpected response from $endpoint');
  }

  SeerrIssue _resolveIssueAvatars(SeerrIssue issue) {
    final creds = _transport.credentials;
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
    return SeerrHelpers.resolveRequestAvatars(request, _transport.credentials);
  }

  // ---- Issues API ----

  Future<SeerrIssuesResponse> getIssues({
    int take = 20,
    int skip = 0,
    String filter = 'all',
    String sort = 'added',
  }) async {
    final data = await _transport.sendJson(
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
    final data = await _transport.sendJson('GET', '/api/v1/issue/count');
    return SeerrIssueCount.fromJson(_requireJsonMap(data, '/api/v1/issue/count'));
  }

  Future<SeerrIssue> getIssue(int issueId) async {
    final data = await _transport.sendJson('GET', '/api/v1/issue/$issueId');
    return _resolveIssueAvatars(SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue/$issueId')));
  }

  Future<SeerrIssue> createIssue({
    required int mediaId,
    required SeerrIssueType issueType,
    required String message,
    int problemSeason = 0,
    int problemEpisode = 0,
  }) async {
    final data = await _transport.sendJson(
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
    final data = await _transport.sendJson(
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
    final data = await _transport.sendJson(
      'POST',
      '/api/v1/issue/$issueId/${status.apiStatusPath}',
      body: const <String, dynamic>{},
    );
    return _resolveIssueAvatars(
      SeerrIssue.fromJson(_requireJsonMap(data, '/api/v1/issue/$issueId/${status.apiStatusPath}')),
    );
  }

  Future<void> deleteIssue(int issueId) async {
    await _transport.sendJson('DELETE', '/api/v1/issue/$issueId', expectJson: false);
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
    final data = await _transport.sendJson('GET', '/api/v1/request', queryParameters: query);
    final parsed = SeerrRequestsResponse.fromJson(_requireJsonMap(data, '/api/v1/request'));
    return SeerrRequestsResponse(
      pageInfo: parsed.pageInfo,
      results: parsed.results?.map(_resolveRequestAvatars).toList(growable: false),
    );
  }

  Future<SeerrRequestCount> getRequestCount() async {
    final data = await _transport.sendJson('GET', '/api/v1/request/count');
    return SeerrRequestCount.fromJson(_requireJsonMap(data, '/api/v1/request/count'));
  }

  Future<SeerrMediaRequest> approveRequest(int requestId) async {
    final data = await _transport.sendJson(
      'POST',
      '/api/v1/request/$requestId/approve',
      body: const <String, dynamic>{},
    );
    _transport.clearPosterCache();
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/approve')),
    );
  }

  Future<SeerrMediaRequest> declineRequest(int requestId) async {
    final data = await _transport.sendJson(
      'POST',
      '/api/v1/request/$requestId/decline',
      body: const <String, dynamic>{},
    );
    _transport.clearPosterCache();
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/decline')),
    );
  }

  Future<SeerrMediaRequest> retryRequest(int requestId) async {
    final data = await _transport.sendJson(
      'POST',
      '/api/v1/request/$requestId/retry',
      body: const <String, dynamic>{},
    );
    _transport.clearPosterCache();
    return _resolveRequestAvatars(
      SeerrMediaRequest.fromJson(_requireJsonMap(data, '/api/v1/request/$requestId/retry')),
    );
  }

  Future<void> deleteRequest(int requestId) async {
    await _transport.sendJson('DELETE', '/api/v1/request/$requestId', expectJson: false);
    _transport.clearPosterCache();
  }

  // ---- Watchlist API ----

  Future<List<SeerrDashboardPosterModel>> getWatchlist({int page = 1}) async {
    final data = await _transport.sendJson(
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
    await _transport.sendJson(
      'POST',
      '/api/v1/watchlist',
      body: <String, dynamic>{
        'tmdbId': tmdbId,
        'mediaType': mediaType == SeerrMediaType.tvshow ? 'tv' : 'movie',
        if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
      },
      expectJson: false,
    );
  }

  Future<void> removeFromWatchlist(int tmdbId) async {
    await _transport.sendJson('DELETE', '/api/v1/watchlist/$tmdbId', expectJson: false);
  }

  // ---- Media Details & Poster Resolution ----

  Future<SeerrMovieDetails?> getMovieDetails(int tmdbId) async {
    final data = await _transport.sendJson('GET', '/api/v1/movie/$tmdbId');
    if (data is! Map<String, dynamic>) return null;
    return SeerrMovieDetails.fromJson(data);
  }

  Future<SeerrTvDetails?> getTvDetails(int tvId) async {
    final data = await _transport.sendJson('GET', '/api/v1/tv/$tvId');
    if (data is! Map<String, dynamic>) return null;
    return SeerrTvDetails.fromJson(data);
  }

  Future<SeerrDiscoverResponse?> searchMedia(String query, {int page = 1}) async {
    if (query.trim().isEmpty) return null;
    final data = await _transport.sendJson(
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

    final cached = _transport.getCachedPoster(mediaType, tmdbId);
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
          mediaInfo: SeerrHelpers.resolveMediaInfoAvatars(details.mediaInfo, _transport.credentials),
          releaseYear: releaseYear,
        );
        _transport.putCachedPoster(mediaType, tmdbId, poster);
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
          mediaInfo: SeerrHelpers.resolveMediaInfoAvatars(details.mediaInfo, _transport.credentials),
          releaseYear: releaseYear,
        );
        _transport.putCachedPoster(mediaType, tmdbId, poster);
        return poster;
      }
    } catch (_) {
      return null;
    }
  }
}
