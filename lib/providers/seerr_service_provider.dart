import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_item_models.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_http_transport.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

const tmbdUrl = 'https://image.tmdb.org/t/p/original';
const kBrowserManagedCookie = seerrBrowserManagedCookie;

class SeerrService {
  SeerrService(this.ref, this._transport);

  final Ref ref;
  final SeerrHttpTransport _transport;

  Map<String, dynamic> _asMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    throw SeerrApiException('Expected JSON object, got ${data.runtimeType}');
  }

  List<T> _asList<T>(dynamic data, T Function(Map<String, dynamic>) fromJson) {
    if (data is! List) {
      throw SeerrApiException('Expected JSON array, got ${data.runtimeType}');
    }
    return data.whereType<Map<String, dynamic>>().map(fromJson).toList(growable: false);
  }

  Future<Response<SeerrStatus>> status() => _transport.sendChopperResponse<SeerrStatus>(
        'GET',
        '/api/v1/status',
        decode: (data) => SeerrStatus.fromJson(_asMap(data)),
      );

  Future<Response<SeerrUserModel>> me() async {
    final response = await _transport.sendChopperResponse<SeerrUserModel>(
      'GET',
      '/api/v1/auth/me',
      decode: (data) => SeerrUserModel.fromJson(_asMap(data)),
    );
    final user = response.body;
    if (user == null) return response;

    final resolved = SeerrHelpers.resolveUserAvatar(user, _transport.credentials);
    if (resolved != null && resolved != user) {
      return response.copyWith(body: resolved);
    }
    return response;
  }

  Future<List<SeerrSonarrServer>> sonarrServers() async {
    final servers = await _transport.sendChopperResponse<List<SeerrSonarrServer>>(
      'GET',
      '/api/v1/service/sonarr',
      decode: (data) => _asList(data, SeerrSonarrServer.fromJson),
    );
    if (!servers.isSuccessful || servers.body == null || servers.body!.isEmpty) {
      return const <SeerrSonarrServer>[];
    }

    final detailed = await Future.wait(
      servers.body!.where((server) => server.id != null).map((server) async {
        try {
          final serverSettings = await _transport.sendChopperResponse<SeerrSonarrServerResponse>(
            'GET',
            '/api/v1/service/sonarr/${server.id!}',
            decode: (data) => SeerrSonarrServerResponse.fromJson(_asMap(data)),
          );
          if (serverSettings.isSuccessful && serverSettings.body != null) {
            final response = serverSettings.body!;
            final resolvedServer = response.server ?? server;
            return resolvedServer.copyWith(
              profiles: response.profiles ?? resolvedServer.profiles,
              tags: response.tags ?? resolvedServer.tags,
              rootFolders: response.rootFolders ?? resolvedServer.rootFolders,
            );
          }
        } catch (_) {
          // Keep the base server entry if detailed settings fail for one instance.
        }
        return server;
      }),
    );

    return detailed;
  }

  Future<List<SeerrRadarrServer>> radarrServers() async {
    final servers = await _transport.sendChopperResponse<List<SeerrRadarrServer>>(
      'GET',
      '/api/v1/service/radarr',
      decode: (data) => _asList(data, SeerrRadarrServer.fromJson),
    );
    if (!servers.isSuccessful || servers.body == null || servers.body!.isEmpty) {
      return const <SeerrRadarrServer>[];
    }

    final detailed = await Future.wait(
      servers.body!.where((server) => server.id != null).map((server) async {
        try {
          final serverSettings = await _transport.sendChopperResponse<SeerrRadarrServerResponse>(
            'GET',
            '/api/v1/service/radarr/${server.id!}',
            decode: (data) => SeerrRadarrServerResponse.fromJson(_asMap(data)),
          );
          if (serverSettings.isSuccessful && serverSettings.body != null) {
            final response = serverSettings.body!;
            final resolvedServer = response.server ?? server;
            return resolvedServer.copyWith(
              profiles: response.profiles ?? resolvedServer.profiles,
              tags: response.tags ?? resolvedServer.tags,
              rootFolders: response.rootFolders ?? resolvedServer.rootFolders,
            );
          }
        } catch (_) {
          // Keep the base server entry if detailed settings fail for one instance.
        }
        return server;
      }),
    );

    return detailed;
  }

  Future<SeerrRatingsResponse?> movieRatings(int movieId) async {
    final response = await _transport.sendChopperResponse<SeerrRatingsResponse>(
      'GET',
      '/api/v1/movie/$movieId/ratingscombined',
      decode: (data) => SeerrRatingsResponse.fromJson(_asMap(data)),
    );
    if (!response.isSuccessful) return null;
    return response.body;
  }

  Future<SeerrRtRating?> tvRatings(int tvId) async {
    final response = await _transport.sendChopperResponse<SeerrRtRating>(
      'GET',
      '/api/v1/tv/$tvId/ratings',
      decode: (data) => SeerrRtRating.fromJson(_asMap(data)),
    );
    if (!response.isSuccessful) return null;
    return response.body;
  }

  Future<List<SeerrUserModel>> users({int? take, int? skip, String sort = 'displayname'}) async {
    final response = await _transport.sendChopperResponse<SeerrUsersResponse>(
      'GET',
      '/api/v1/user',
      queryParameters: SeerrHttpTransport.compactQuery({
        'take': take,
        'skip': skip,
        'sort': sort,
      }),
      decode: (data) => SeerrUsersResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrUserModel>[];
    final creds = _transport.credentials;

    return results
        .map((user) => SeerrHelpers.resolveUserAvatar(user, creds) ?? user)
        .toList(growable: false);
  }

  Future<SeerrUserQuota?> userQuota({required int userId}) async {
    final response = await _transport.sendChopperResponse<SeerrUserQuota>(
      'GET',
      '/api/v1/user/$userId/quota',
      decode: (data) => SeerrUserQuota.fromJson(_asMap(data)),
    );
    if (!response.isSuccessful) return null;
    return response.body;
  }

  SeerrDashboardPosterModel _posterFromDetails({
    required SeerrMediaType type,
    required int tmdbId,
    required String title,
    required String overview,
    required String? posterUrl,
    required SeerrMediaStatus? mediaStatus,
    required String? backdropUrl,
    SeerrMediaInfo? mediaInfo,
    String? jellyfinItemId,
    List<SeerrSeason>? seasons,
    Map<int, SeerrMediaStatus>? seasonStatuses,
    String? releaseYear,
    SeerrRequestStatus? requestStatus,
  }) {
    final keyPrefix = type == SeerrMediaType.movie ? 'tmdb_movie_$tmdbId' : 'tmdb_tv_$tmdbId';
    final id = type == SeerrMediaType.movie ? 'tmdb:movie:$tmdbId' : 'tmdb:tv:$tmdbId';

    return SeerrDashboardPosterModel(
      id: id,
      type: type,
      tmdbId: tmdbId,
      jellyfinItemId: jellyfinItemId,
      title: title,
      overview: overview,
      images: ImagesData(
        primary: posterUrl != null ? ImageData(path: posterUrl, key: '${keyPrefix}_primary') : null,
        backDrop: backdropUrl != null ? [ImageData(path: backdropUrl, key: '${keyPrefix}_backdrop')] : null,
      ),
      mediaStatus: mediaStatus ?? SeerrMediaStatus.unknown,
      requestStatus: requestStatus,
      seasons: seasons,
      seasonStatuses: seasonStatuses,
      mediaInfo: SeerrHelpers.resolveMediaInfoAvatars(mediaInfo, _transport.credentials),
      releaseYear: releaseYear,
    );
  }

  SeerrDashboardPosterModel posterFromMovieDetails(SeerrMovieDetails details, {int? fallbackTmdbId}) {
    final tmdbId = details.id ?? fallbackTmdbId ?? 0;
    String? releaseYear;
    final releaseDate = details.releaseDate;
    if (releaseDate != null && releaseDate.isNotEmpty) {
      releaseYear = releaseDate.split('-').first;
    }
    return _posterFromDetails(
      type: SeerrMediaType.movie,
      tmdbId: tmdbId,
      jellyfinItemId: details.mediaInfo?.primaryJellyfinMediaId,
      title: details.title ?? details.originalTitle ?? '',
      overview: details.overview ?? '',
      posterUrl: details.posterUrl,
      backdropUrl: details.backdropUrl,
      mediaStatus: details.mediaInfo?.mediaStatus,
      mediaInfo: details.mediaInfo,
      releaseYear: releaseYear,
    );
  }

  SeerrDashboardPosterModel posterFromTvDetails(SeerrTvDetails details, {int? fallbackTmdbId}) {
    final tmdbId = details.id ?? fallbackTmdbId ?? 0;
    final seasonStatusMap = SeerrHelpers.buildSeasonStatusMap(details);
    String? releaseYear;
    final firstAirDate = details.firstAirDate;
    if (firstAirDate != null && firstAirDate.isNotEmpty) {
      releaseYear = firstAirDate.split('-').first;
    }
    return _posterFromDetails(
      type: SeerrMediaType.tvshow,
      tmdbId: tmdbId,
      jellyfinItemId: details.mediaInfo?.primaryJellyfinMediaId,
      title: details.name ?? details.originalName ?? '',
      overview: details.overview ?? '',
      posterUrl: details.posterUrl,
      backdropUrl: details.backdropUrl,
      mediaStatus: details.mediaInfo?.mediaStatus,
      seasons: details.seasons,
      seasonStatuses: seasonStatusMap.isEmpty ? null : seasonStatusMap,
      mediaInfo: details.mediaInfo,
      releaseYear: releaseYear,
    );
  }

  SeerrDashboardPosterModel? posterFromPersonCredit(SeerrPersonCredit credit) {
    final type = credit.mediaType ?? (credit.firstAirDate != null ? SeerrMediaType.tvshow : SeerrMediaType.movie);
    if (type == SeerrMediaType.person) return null;
    final tmdbId = credit.id ?? credit.mediaInfo?.tmdbId;
    if (tmdbId == null) return null;

    final title =
        type == SeerrMediaType.tvshow ? (credit.name ?? credit.title ?? '') : (credit.title ?? credit.name ?? '');
    if (title.isEmpty) return null;

    String? releaseYear;
    final dateString = type == SeerrMediaType.tvshow ? credit.firstAirDate : credit.releaseDate;
    if (dateString != null && dateString.isNotEmpty) {
      releaseYear = dateString.split('-').first;
    }

    return _posterFromDetails(
      type: type,
      tmdbId: tmdbId,
      jellyfinItemId: credit.mediaInfo?.primaryJellyfinMediaId,
      title: title,
      overview: credit.overview ?? '',
      posterUrl: resolveImageUrl(path: credit.internalPosterPath),
      backdropUrl: resolveImageUrl(path: credit.internalBackdropPath),
      mediaStatus: credit.mediaInfo?.mediaStatus,
      mediaInfo: credit.mediaInfo,
      releaseYear: releaseYear,
    );
  }

  Future<SeerrDashboardPosterModel?> fetchDashboardPosterFromIds({
    int? tmdbId,
    int? tvdbId,
    String? language,
    SeerrMediaType? mediaType,
  }) async {
    final isOffline = ref.read(offlineStateProvider);
    if (isOffline || tmdbId == null) return null;

    final isTv = mediaType == SeerrMediaType.tvshow || (mediaType == null && tvdbId != null);
    if (isTv) {
      final tvResponse = await tvDetails(tvId: tmdbId, language: language);
      if (!tvResponse.isSuccessful || tvResponse.body == null) return null;
      return posterFromTvDetails(tvResponse.body!, fallbackTmdbId: tmdbId);
    } else {
      final movieResponse = await movieDetails(tmdbId: tmdbId, language: language);
      if (!movieResponse.isSuccessful || movieResponse.body == null) return null;
      return posterFromMovieDetails(movieResponse.body!, fallbackTmdbId: tmdbId);
    }
  }

  Future<Response<SeerrMovieDetails>> movieDetails({required int tmdbId, String? language}) async {
    final response = await _transport.sendChopperResponse<SeerrMovieDetails>(
      'GET',
      '/api/v1/movie/$tmdbId',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrMovieDetails.fromJson(_asMap(data)),
    );
    final details = response.body;
    if (details == null || details.mediaInfo == null) return response;
    final resolvedInfo = SeerrHelpers.resolveMediaInfoAvatars(details.mediaInfo, _transport.credentials);
    if (resolvedInfo == details.mediaInfo) return response;
    return response.copyWith(
      body: SeerrMovieDetails(
        id: details.id,
        title: details.title,
        originalTitle: details.originalTitle,
        overview: details.overview,
        internalPosterPath: details.internalPosterPath,
        internalBackdropPath: details.internalBackdropPath,
        releaseDate: details.releaseDate,
        voteAverage: details.voteAverage,
        voteCount: details.voteCount,
        runtime: details.runtime,
        genres: details.genres,
        relatedVideos: details.relatedVideos,
        mediaInfo: resolvedInfo,
        externalIds: details.externalIds,
        credits: details.credits,
        mediaId: details.mediaId,
        contentRatings: details.contentRatings,
      ),
    );
  }

  Future<Response<SeerrTvDetails>> tvDetails({required int tvId, String? language}) async {
    final response = await _transport.sendChopperResponse<SeerrTvDetails>(
      'GET',
      '/api/v1/tv/$tvId',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrTvDetails.fromJson(_asMap(data)),
    );
    final details = response.body;
    if (details == null || details.mediaInfo == null) return response;
    final resolvedInfo = SeerrHelpers.resolveMediaInfoAvatars(details.mediaInfo, _transport.credentials);
    if (resolvedInfo == details.mediaInfo) return response;
    return response.copyWith(
      body: SeerrTvDetails(
        id: details.id,
        name: details.name,
        originalName: details.originalName,
        overview: details.overview,
        internalPosterPath: details.internalPosterPath,
        internalBackdropPath: details.internalBackdropPath,
        firstAirDate: details.firstAirDate,
        lastAirDate: details.lastAirDate,
        voteAverage: details.voteAverage,
        voteCount: details.voteCount,
        numberOfSeasons: details.numberOfSeasons,
        numberOfEpisodes: details.numberOfEpisodes,
        genres: details.genres,
        seasons: details.seasons,
        relatedVideos: details.relatedVideos,
        mediaInfo: resolvedInfo,
        externalIds: details.externalIds,
        keywords: details.keywords,
        credits: details.credits,
        mediaId: details.mediaId,
        contentRatings: details.contentRatings,
      ),
    );
  }

  Future<Response<SeerrSeasonDetails>> seasonDetails({
    required int tvId,
    required int seasonNumber,
    String? language,
  }) {
    return _transport.sendChopperResponse<SeerrSeasonDetails>(
      'GET',
      '/api/v1/tv/$tvId/season/$seasonNumber',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrSeasonDetails.fromJson(_asMap(data)),
    );
  }

  Future<Response<SeerrCombinedCreditsResponse>> personCombinedCredits({
    required int personId,
    String? language,
  }) {
    return _transport.sendChopperResponse<SeerrCombinedCreditsResponse>(
      'GET',
      '/api/v1/person/$personId/combined_credits',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrCombinedCreditsResponse.fromJson(_asMap(data)),
    );
  }

  Future<Response<SeerrRequestsResponse>> listRequests({
    int? take,
    int? skip,
    RequestFilter? filter,
    RequestSort? sort,
    SortDirection? sortDirection,
    int? requestedBy,
  }) async {
    final response = await _transport.sendChopperResponse<SeerrRequestsResponse>(
      'GET',
      '/api/v1/request',
      queryParameters: SeerrHttpTransport.compactQuery({
        'take': take,
        'skip': skip,
        'filter': filter?.value,
        'sort': sort?.value,
        'sortDirection': sortDirection?.value,
        'requestedBy': requestedBy,
      }),
      decode: (data) => SeerrRequestsResponse.fromJson(_asMap(data)),
    );
    final body = response.body;
    if (body == null || body.results == null) return response;
    final creds = _transport.credentials;
    return response.copyWith(
      body: SeerrRequestsResponse(
        pageInfo: body.pageInfo,
        results: body.results!.map((r) => SeerrHelpers.resolveRequestAvatars(r, creds)).toList(growable: false),
      ),
    );
  }

  Future<Response<SeerrMediaResponse>> media({
    int? take,
    int? skip,
    MediaFilter? filter,
    MediaSort? sort,
  }) {
    return _transport.sendChopperResponse<SeerrMediaResponse>(
      'GET',
      '/api/v1/media',
      queryParameters: SeerrHttpTransport.compactQuery({
        'take': take,
        'skip': skip,
        'filter': filter?.value,
        'sort': sort?.value,
      }),
      decode: (data) => SeerrMediaResponse.fromJson(_asMap(data)),
    );
  }

  Future<List<SeerrDashboardPosterModel>> discoverTrending({int? page, String? language}) async {
    final response = await discoverTrendingPaged(page: page, language: language);
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  SeerrMediaType? _resolveMediaType(SeerrDiscoverItem item) {
    switch (item.mediaType) {
      case SeerrMediaType.movie:
        return SeerrMediaType.movie;
      case SeerrMediaType.tvshow:
        return SeerrMediaType.tvshow;
      case SeerrMediaType.person:
        return null;
      case null:
        if (item.mediaInfo?.tvdbId != null || item.firstAirDate != null) {
          return SeerrMediaType.tvshow;
        } else if (item.mediaInfo?.tmdbId != null || item.releaseDate != null) {
          return SeerrMediaType.movie;
        }
        return null;
    }
  }

  SeerrDashboardPosterModel? _posterFromDiscoverItem(SeerrDiscoverItem item) {
    final type = _resolveMediaType(item);
    if (type == null) return null;

    final tmdbId = item.id ?? item.mediaInfo?.tmdbId ?? 0;
    final title = type == SeerrMediaType.tvshow
        ? (item.name ?? item.originalName ?? item.title ?? '')
        : (item.title ?? item.originalTitle ?? item.name ?? '');

    String? releaseYear;
    final dateString = type == SeerrMediaType.tvshow ? item.firstAirDate : item.releaseDate;
    if (dateString != null && dateString.isNotEmpty) {
      releaseYear = dateString.split('-').first;
    }

    return _posterFromDetails(
      type: type,
      tmdbId: tmdbId,
      jellyfinItemId: item.mediaInfo?.primaryJellyfinMediaId,
      title: title,
      overview: item.overview ?? '',
      posterUrl: item.posterUrl,
      backdropUrl: item.backdropUrl,
      mediaStatus: item.mediaInfo?.status != null ? SeerrMediaStatus.fromRaw(item.mediaInfo?.status) : null,
      mediaInfo: item.mediaInfo,
      releaseYear: releaseYear,
    );
  }

  Future<List<SeerrDashboardPosterModel>> discoverPopularMovies({int? page, String? language}) async {
    final response = await discoverMovies(
      page: page,
      language: language,
      sortBy: SeerrSortBy.popularityDesc.valueForMode(SeerrSearchMode.discoverMovies),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverPopularSeries({int? page, String? language}) async {
    final response = await discoverTv(
      page: page,
      language: language,
      sortBy: SeerrSortBy.popularityDesc.valueForMode(SeerrSearchMode.discoverTv),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverExpectedMovies({int? page, String? language}) async {
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/discover/movies/upcoming',
      queryParameters: SeerrHttpTransport.compactQuery({'page': page, 'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverExpectedSeries({int? page, String? language}) async {
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/discover/tv/upcoming',
      queryParameters: SeerrHttpTransport.compactQuery({'page': page, 'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverRelatedMovies({
    required int tmdbId,
    String? language,
  }) async {
    final isOffline = ref.read(offlineStateProvider);
    if (isOffline) return const [];
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/movie/$tmdbId/similar',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverRelatedSeries({
    required int tmdbId,
    String? language,
  }) async {
    final isOffline = ref.read(offlineStateProvider);
    if (isOffline) return const [];
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/tv/$tmdbId/similar',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverRecommendedMovies({
    required int tmdbId,
    String? language,
  }) async {
    final isOffline = ref.read(offlineStateProvider);
    if (isOffline) return const [];
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/movie/$tmdbId/recommendations',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<List<SeerrDashboardPosterModel>> discoverRecommendedSeries({
    required int tmdbId,
    String? language,
  }) async {
    final isOffline = ref.read(offlineStateProvider);
    if (isOffline) return const [];
    final response = await _transport.sendChopperResponse<SeerrDiscoverResponse>(
      'GET',
      '/api/v1/tv/$tmdbId/recommendations',
      queryParameters: SeerrHttpTransport.compactQuery({'language': language}),
      decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
    );
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];
    return results.map(_posterFromDiscoverItem).whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  Future<Response<SeerrRequestsResponse>> myRequests({
    int? take,
    int? skip,
  }) async {
    final meResponse = await me();
    if (!meResponse.isSuccessful) {
      return Response(
        meResponse.base,
        null,
        error: meResponse.error ?? 'Failed to fetch Seerr user',
      );
    }
    final userId = meResponse.body?.id;
    if (userId == null) {
      return Response(
        meResponse.base,
        null,
        error: 'No user id returned by Seerr',
      );
    }

    final response = await _transport.sendChopperResponse<SeerrRequestsResponse>(
      'GET',
      '/api/v1/user/$userId/requests',
      queryParameters: SeerrHttpTransport.compactQuery({'take': take, 'skip': skip}),
      decode: (data) => SeerrRequestsResponse.fromJson(_asMap(data)),
    );
    final body = response.body;
    if (body == null || body.results == null) return response;
    final creds = _transport.credentials;
    return response.copyWith(
      body: SeerrRequestsResponse(
        pageInfo: body.pageInfo,
        results: body.results!.map((r) => SeerrHelpers.resolveRequestAvatars(r, creds)).toList(growable: false),
      ),
    );
  }

  Future<Response<SeerrMediaRequest>> requestMovie({
    required int tmdbId,
    bool? is4k,
    int? userId,
    int? serverId,
    int? profileId,
    String? rootFolder,
    List<int>? tags,
  }) async {
    final response = await _transport.sendChopperResponse<SeerrMediaRequest>(
      'POST',
      '/api/v1/request',
      body: SeerrCreateRequestBody(
        mediaType: 'movie',
        mediaId: tmdbId,
        is4k: is4k ?? false,
        userId: userId,
        serverId: serverId,
        profileId: profileId,
        rootFolder: rootFolder,
        tags: tags?.isEmpty == true ? null : tags,
      ).toJson(),
      decode: (data) => SeerrMediaRequest.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) {
      _transport.invalidatePoster(SeerrMediaType.movie, tmdbId);
    }
    return response;
  }

  Future<Response<SeerrMediaRequest>> requestSeries({
    required int tmdbId,
    bool? is4k,
    List<int>? seasons,
    int? userId,
    int? serverId,
    int? profileId,
    String? rootFolder,
    List<int>? tags,
  }) async {
    final response = await _transport.sendChopperResponse<SeerrMediaRequest>(
      'POST',
      '/api/v1/request',
      body: SeerrCreateRequestBody(
        mediaType: 'tv',
        mediaId: tmdbId,
        is4k: is4k ?? false,
        seasons: seasons?.isEmpty == true ? null : seasons,
        userId: userId,
        serverId: serverId,
        profileId: profileId,
        rootFolder: rootFolder,
        tags: tags?.isEmpty == true ? null : tags,
      ).toJson(),
      decode: (data) => SeerrMediaRequest.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) {
      _transport.invalidatePoster(SeerrMediaType.tvshow, tmdbId);
    }
    return response;
  }

  Future<Response<SeerrMediaRequest>> approveRequest({required int requestId}) async {
    final response = await _transport.sendChopperResponse<SeerrMediaRequest>(
      'POST',
      '/api/v1/request/$requestId/approve',
      body: const <String, dynamic>{},
      decode: (data) => SeerrMediaRequest.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<SeerrMediaRequest>> declineRequest({required int requestId}) async {
    final response = await _transport.sendChopperResponse<SeerrMediaRequest>(
      'POST',
      '/api/v1/request/$requestId/decline',
      body: const <String, dynamic>{},
      decode: (data) => SeerrMediaRequest.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<SeerrMediaRequest>> retryRequest({required int requestId}) async {
    final response = await _transport.sendChopperResponse<SeerrMediaRequest>(
      'POST',
      '/api/v1/request/$requestId/retry',
      body: const <String, dynamic>{},
      decode: (data) => SeerrMediaRequest.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<dynamic>> deleteRequest({required int requestId}) async {
    final response = await _transport.sendChopperResponse<dynamic>(
      'DELETE',
      '/api/v1/request/$requestId',
      allowEmptyBody: true,
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<dynamic>> deleteMedia({required int mediaId}) async {
    final response = await _transport.sendChopperResponse<dynamic>(
      'DELETE',
      '/api/v1/media/$mediaId',
      allowEmptyBody: true,
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<dynamic>> deleteMediaFile({required int mediaId, bool? is4k}) async {
    final response = await _transport.sendChopperResponse<dynamic>(
      'DELETE',
      '/api/v1/media/$mediaId/file',
      queryParameters: SeerrHttpTransport.compactQuery({'is4k': is4k}),
      allowEmptyBody: true,
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<Response<SeerrMediaInfo>> updateMediaStatus({
    required int mediaId,
    required String status,
    Map<String, dynamic>? body,
  }) async {
    final response = await _transport.sendChopperResponse<SeerrMediaInfo>(
      'POST',
      '/api/v1/media/$mediaId/$status',
      body: body ?? const <String, dynamic>{},
      decode: (data) => SeerrMediaInfo.fromJson(_asMap(data)),
    );
    if (response.isSuccessful) _transport.clearPosterCache();
    return response;
  }

  Future<List<SeerrDashboardPosterModel>> searchPosters({required String query, int? page, String? language}) async {
    if (query.trim().isEmpty) return const [];

    final response = await search(query: query, page: page, language: language);
    final results = response.body?.results ?? const <SeerrDiscoverItem>[];

    final items = <SeerrDashboardPosterModel>[];
    for (final result in results) {
      final poster = _posterFromDiscoverItem(result);
      if (poster == null) continue;
      items.add(poster);
    }
    return items;
  }

  Future<Response<List<SeerrGenre>>> getMovieGenres() => _transport.sendChopperResponse<List<SeerrGenre>>(
        'GET',
        '/api/v1/genres/movie',
        decode: (data) => _asList(data, SeerrGenre.fromJson),
      );

  Future<Response<List<SeerrGenre>>> getTvGenres() => _transport.sendChopperResponse<List<SeerrGenre>>(
        'GET',
        '/api/v1/genres/tv',
        decode: (data) => _asList(data, SeerrGenre.fromJson),
      );

  Future<Response<List<SeerrWatchProvider>>> getMovieWatchProviders({String? watchRegion}) {
    return _transport.sendChopperResponse<List<SeerrWatchProvider>>(
      'GET',
      '/api/v1/watchproviders/movies',
      queryParameters: SeerrHttpTransport.compactQuery({'watchRegion': watchRegion}),
      decode: (data) => _asList(data, SeerrWatchProvider.fromJson),
    );
  }

  Future<Response<List<SeerrWatchProvider>>> getTvWatchProviders({String? watchRegion}) {
    return _transport.sendChopperResponse<List<SeerrWatchProvider>>(
      'GET',
      '/api/v1/watchproviders/tv',
      queryParameters: SeerrHttpTransport.compactQuery({'watchRegion': watchRegion}),
      decode: (data) => _asList(data, SeerrWatchProvider.fromJson),
    );
  }

  Future<Response<List<SeerrWatchProviderRegion>>> getWatchProviderRegions() =>
      _transport.sendChopperResponse<List<SeerrWatchProviderRegion>>(
        'GET',
        '/api/v1/watchproviders/regions',
        decode: (data) => _asList(data, SeerrWatchProviderRegion.fromJson),
      );

  Future<Response<SeerrCertificationsResponse>> getMovieCertifications() =>
      _transport.sendChopperResponse<SeerrCertificationsResponse>(
        'GET',
        '/api/v1/certifications/movie',
        decode: (data) => SeerrCertificationsResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrCertificationsResponse>> getTvCertifications() =>
      _transport.sendChopperResponse<SeerrCertificationsResponse>(
        'GET',
        '/api/v1/certifications/tv',
        decode: (data) => SeerrCertificationsResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrDiscoverResponse>> discoverTrendingPaged({int? page, String? language}) =>
      _transport.sendChopperResponse<SeerrDiscoverResponse>(
        'GET',
        '/api/v1/discover/trending',
        queryParameters: SeerrHttpTransport.compactQuery({'page': page, 'language': language}),
        decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrDiscoverResponse>> discoverMovies({
    int? page,
    String? language,
    String? sortBy,
    String? genre,
    int? studio,
    String? primaryReleaseDateGte,
    String? primaryReleaseDateLte,
    double? voteAverageGte,
    double? voteAverageLte,
    int? withRuntimeGte,
    int? withRuntimeLte,
    String? watchRegion,
    String? watchProviders,
    String? certification,
    String? certificationCountry,
    String? certificationMode,
  }) =>
      _transport.sendChopperResponse<SeerrDiscoverResponse>(
        'GET',
        '/api/v1/discover/movies',
        queryParameters: SeerrHttpTransport.compactQuery({
          'page': page,
          'language': language,
          'sortBy': sortBy,
          'genre': genre,
          'studio': studio,
          'primaryReleaseDateGte': primaryReleaseDateGte,
          'primaryReleaseDateLte': primaryReleaseDateLte,
          'voteAverageGte': voteAverageGte,
          'voteAverageLte': voteAverageLte,
          'withRuntimeGte': withRuntimeGte,
          'withRuntimeLte': withRuntimeLte,
          'watchRegion': watchRegion,
          'watchProviders': watchProviders,
          'certification': certification,
          'certificationCountry': certificationCountry,
          'certificationMode': certificationMode,
        }),
        decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrDiscoverResponse>> discoverTv({
    int? page,
    String? language,
    String? sortBy,
    String? genre,
    String? firstAirDateGte,
    String? firstAirDateLte,
    double? voteAverageGte,
    double? voteAverageLte,
    String? watchRegion,
    String? watchProviders,
  }) =>
      _transport.sendChopperResponse<SeerrDiscoverResponse>(
        'GET',
        '/api/v1/discover/tv',
        queryParameters: SeerrHttpTransport.compactQuery({
          'page': page,
          'language': language,
          'sortBy': sortBy,
          'genre': genre,
          'firstAirDateGte': firstAirDateGte,
          'firstAirDateLte': firstAirDateLte,
          'voteAverageGte': voteAverageGte,
          'voteAverageLte': voteAverageLte,
          'watchRegion': watchRegion,
          'watchProviders': watchProviders,
        }),
        decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrDiscoverResponse>> search({
    required String query,
    int? page,
    String? language,
  }) =>
      _transport.sendChopperResponse<SeerrDiscoverResponse>(
        'GET',
        '/api/v1/search',
        queryParameters: SeerrHttpTransport.compactQuery({
          'query': query,
          'page': page,
          'language': language,
        }),
        decode: (data) => SeerrDiscoverResponse.fromJson(_asMap(data)),
      );

  Future<Response<SeerrSearchCompanyResponse>> searchCompany({
    required String query,
    int? page,
  }) =>
      _transport.sendChopperResponse<SeerrSearchCompanyResponse>(
        'GET',
        '/api/v1/search/company',
        queryParameters: SeerrHttpTransport.compactQuery({
          'query': query,
          'page': page,
        }),
        decode: (data) => SeerrSearchCompanyResponse.fromJson(_asMap(data)),
      );

  SeerrDashboardPosterModel? posterFromDiscoverItem(SeerrDiscoverItem item) => _posterFromDiscoverItem(item);

  Future<String> authenticateLocal({
    required String email,
    required String password,
    Map<String, String>? headers,
  }) async {
    final response = await _transport.sendChopperResponse<SeerrUserModel>(
      'POST',
      '/api/v1/auth/local',
      body: SeerrAuthLocalBody(email: email, password: password).toJson(),
      extraHeaders: headers,
      includeAuth: false,
      decode: (data) => SeerrUserModel.fromJson(_asMap(data)),
    );
    return _requireSessionCookie(response, label: 'Local');
  }

  Future<String> authenticateJellyfin({
    required String username,
    required String password,
    Map<String, String>? headers,
  }) async {
    final response = await _authenticateJellyfin(
      username: username,
      password: password,
      headers: headers,
    );
    return _requireSessionCookie(response, label: 'Jellyfin');
  }

  Future<void> logout() async {
    await _transport.sendRaw('POST', '/api/v1/auth/logout');
    _transport.clearPosterCache();
  }

  String? _jellyfinServerHostname() {
    final serverUrl = ref.read(userProvider)?.credentials.url;
    if (serverUrl == null || serverUrl.trim().isEmpty) return null;
    final parsed = Uri.tryParse(serverUrl.trim());
    if (parsed == null || parsed.host.isEmpty) return null;
    return parsed.host;
  }

  Future<Response<SeerrUserModel>> _authenticateJellyfin({
    required String username,
    required String password,
    Map<String, String>? headers,
  }) async {
    var response = await _transport.sendChopperResponse<SeerrUserModel>(
      'POST',
      '/api/v1/auth/jellyfin',
      body: SeerrAuthJellyfinBody(username: username, password: password).toJson(),
      extraHeaders: headers,
      includeAuth: false,
      decode: (data) => SeerrUserModel.fromJson(_asMap(data)),
    );

    if (!response.isSuccessful && _shouldRetryWithHostname(response)) {
      final jellyfinHost = _jellyfinServerHostname();
      if (jellyfinHost != null) {
        response = await _transport.sendChopperResponse<SeerrUserModel>(
          'POST',
          '/api/v1/auth/jellyfin',
          body: SeerrAuthJellyfinBody(
            username: username,
            password: password,
            hostname: jellyfinHost,
          ).toJson(),
          extraHeaders: headers,
          includeAuth: false,
          decode: (data) => SeerrUserModel.fromJson(_asMap(data)),
        );
      }
    }

    return response;
  }

  bool _shouldRetryWithHostname(Response<dynamic> response) {
    final details = response.error ?? response.body;
    final detailsString = details?.toString().toLowerCase() ?? '';
    return detailsString.contains('hostname') &&
        (detailsString.contains('not configured') ||
            detailsString.contains('missing') ||
            detailsString.contains('required'));
  }

  String _requireSessionCookie(Response<dynamic> response, {required String label}) {
    if (!response.isSuccessful) {
      final details = response.error ?? response.body;
      final detailSuffix = (details != null && details.toString().trim().isNotEmpty) ? ': $details' : '';
      throw SeerrApiException(
        '$label authentication failed$detailSuffix',
        statusCode: response.statusCode,
      );
    }
    final cookie = _extractSessionCookie(response);
    if (cookie == null || cookie.isEmpty) {
      throw const SeerrApiException('No session cookie returned by server');
    }
    return cookie;
  }

  String? _extractSessionCookie(Response<dynamic> response) {
    String? setCookie;
    for (final entry in response.base.headers.entries) {
      if (entry.key.toLowerCase() == 'set-cookie') {
        setCookie = entry.value;
        break;
      }
    }
    if (setCookie == null || setCookie.isEmpty) {
      return kIsWeb ? seerrBrowserManagedCookie : null;
    }
    final extracted = SeerrHelpers.extractSessionCookie(setCookie);
    if (extracted != null && extracted.isNotEmpty) {
      return extracted;
    }
    return kIsWeb ? seerrBrowserManagedCookie : null;
  }
}
