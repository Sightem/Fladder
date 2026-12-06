import 'dart:async';

import 'package:chopper/chopper.dart' show Response;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_service_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

part 'seerr_details_provider.freezed.dart';
part 'seerr_details_provider.g.dart';

@riverpod
class SeerrDetails extends _$SeerrDetails {
  int _fetchToken = 0;

  SeerrService get api => ref.read(seerrApiProvider);

  @override
  SeerrDetailsModel build({
    required int tmdbId,
    required SeerrMediaType mediaType,
    SeerrDashboardPosterModel? poster,
  }) {
    ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
    final buildToken = ++_fetchToken;

    Future<void>.microtask(() {
      if (!ref.mounted || buildToken != _fetchToken) return;
      fetch();
    });

    return SeerrDetailsModel(
      tmdbId: tmdbId,
      mediaType: mediaType,
      poster: poster,
      seasonStatuses: poster?.seasonStatuses ?? const {},
      recommended: const [],
      similar: const [],
    );
  }

  /// Seeds an initial poster preview (e.g. from navigation arguments) without
  /// placing [SeerrDashboardPosterModel] into the Riverpod family key.
  void seedPoster(SeerrDashboardPosterModel? initialPoster) {
    if (!ref.mounted || initialPoster == null || state.poster != null) return;
    state = state.copyWith(
      poster: initialPoster,
      seasonStatuses: initialPoster.seasonStatuses ?? state.seasonStatuses,
    );
  }

  Future<void> fetch() async {
    if (!ref.mounted) return;
    final token = ++_fetchToken;
    final currentTmdbId = state.tmdbId;
    final currentMediaType = state.mediaType;
    if (currentTmdbId == null || currentMediaType == null || currentMediaType == SeerrMediaType.person) {
      return;
    }

    final isTv = currentMediaType == SeerrMediaType.tvshow;
    final service = api;

    // Fetch current Seerr user alongside the single primary details call.
    final userFuture = ref
        .read(seerrUserProvider.notifier)
        .refreshUser()
        .catchError((Object _) => ref.mounted ? ref.read(seerrUserProvider) : null);

    if (isTv) {
      Response<SeerrTvDetails>? tvDetailsResponse;
      try {
        tvDetailsResponse = await service.tvDetails(tvId: currentTmdbId);
      } catch (_) {
        tvDetailsResponse = null;
      }
      final currentUserBody = await userFuture;
      if (!ref.mounted || token != _fetchToken) return;

      if (currentUserBody != null) {
        state = state.copyWith(currentUser: currentUserBody);
      }

      if (tvDetailsResponse != null && tvDetailsResponse.isSuccessful && tvDetailsResponse.body != null) {
        final details = tvDetailsResponse.body!;
        final seasonStatusMap = SeerrHelpers.buildSeasonStatusMap(details);
        final userRegion = currentUserBody?.settings?.discoverRegion ?? 'US';
        final contentRating = SeerrHelpers.extractContentRating(details.contentRatings, userRegion);
        final updatedPoster = api.posterFromTvDetails(details, fallbackTmdbId: currentTmdbId);

        state = state.copyWith(
          currentUser: currentUserBody ?? state.currentUser,
          poster: updatedPoster,
          genres: details.genres ?? const [],
          relatedVideos: details.relatedVideos ?? const [],
          voteAverage: details.voteAverage,
          contentRating: contentRating,
          releaseDate: details.firstAirDate,
          people: _mapCredits(details.credits),
          seasonStatuses: seasonStatusMap,
          externalIds: details.externalIds ?? state.externalIds,
        );
      }

      // Secondary fetches run in parallel with isolated error handling so a
      // ratings/recommendations failure never wipes primary details or user state.
      SeerrRtRating? rtRating;
      List<SeerrDashboardPosterModel>? recommended;
      List<SeerrDashboardPosterModel>? related;

      await Future.wait([
        api.tvRatings(currentTmdbId).then((value) => rtRating = value).catchError((Object _) => null),
        api
            .discoverRecommendedSeries(tmdbId: currentTmdbId)
            .then((value) => recommended = value)
            .catchError((Object _) => const <SeerrDashboardPosterModel>[]),
        api
            .discoverRelatedSeries(tmdbId: currentTmdbId)
            .then((value) => related = value)
            .catchError((Object _) => const <SeerrDashboardPosterModel>[]),
      ]);
      if (!ref.mounted || token != _fetchToken) return;

      state = state.copyWith(
        ratings: rtRating != null ? SeerrRatingsResponse(rt: rtRating) : state.ratings,
        recommended: recommended ?? state.recommended,
        similar: related ?? state.similar,
      );
    } else {
      Response<SeerrMovieDetails>? movieDetailsResponse;
      try {
        movieDetailsResponse = await api.movieDetails(tmdbId: currentTmdbId);
      } catch (_) {
        movieDetailsResponse = null;
      }
      final currentUserBody = await userFuture;
      if (!ref.mounted || token != _fetchToken) return;

      if (currentUserBody != null) {
        state = state.copyWith(currentUser: currentUserBody);
      }

      if (movieDetailsResponse != null && movieDetailsResponse.isSuccessful && movieDetailsResponse.body != null) {
        final details = movieDetailsResponse.body!;
        final userRegion = currentUserBody?.settings?.discoverRegion ?? 'US';
        final contentRating = SeerrHelpers.extractContentRating(details.contentRatings, userRegion);
        final updatedPoster = api.posterFromMovieDetails(details, fallbackTmdbId: currentTmdbId);

        state = state.copyWith(
          currentUser: currentUserBody ?? state.currentUser,
          poster: updatedPoster,
          genres: details.genres ?? const [],
          relatedVideos: details.relatedVideos ?? const [],
          voteAverage: details.voteAverage,
          contentRating: contentRating,
          releaseDate: details.releaseDate,
          people: _mapCredits(details.credits),
          externalIds: details.externalIds ?? state.externalIds,
        );
      }

      SeerrRatingsResponse? ratings;
      List<SeerrDashboardPosterModel>? recommended;
      List<SeerrDashboardPosterModel>? related;

      await Future.wait([
        api.movieRatings(currentTmdbId).then((value) => ratings = value).catchError((Object _) => null),
        api
            .discoverRecommendedMovies(tmdbId: currentTmdbId)
            .then((value) => recommended = value)
            .catchError((Object _) => const <SeerrDashboardPosterModel>[]),
        api
            .discoverRelatedMovies(tmdbId: currentTmdbId)
            .then((value) => related = value)
            .catchError((Object _) => const <SeerrDashboardPosterModel>[]),
      ]);
      if (!ref.mounted || token != _fetchToken) return;

      state = state.copyWith(
        ratings: ratings ?? state.ratings,
        recommended: recommended ?? state.recommended,
        similar: related ?? state.similar,
      );
    }
  }

  List<Person> _mapCredits(SeerrCredits? credits) {
    if (credits == null) return const [];

    final people = <Person>[];
    final seen = <String>{};

    void addPerson({
      int? id,
      required String name,
      String? role,
      String? profileUrl,
      PersonKind? type,
    }) {
      final safeName = name.trim();
      if (safeName.isEmpty) return;

      final dedupeKey = '${id ?? safeName}::${role ?? ''}';
      if (!seen.add(dedupeKey)) return;

      ImageData? image;
      if (profileUrl != null && profileUrl.isNotEmpty) {
        image = ImageData(path: profileUrl, key: 'seerr_person_${id ?? safeName.hashCode}');
      }

      people.add(
        Person(
          id: (id ?? safeName.hashCode).toString(),
          name: safeName,
          role: role ?? '',
          image: image,
          type: type,
        ),
      );
    }

    for (final cast in credits.cast ?? const <SeerrCast>[]) {
      addPerson(
        id: cast.id,
        name: cast.name ?? '',
        role: (cast.character?.trim().isEmpty ?? true) ? null : cast.character,
        profileUrl: cast.profileUrl,
        type: PersonKind.actor,
      );
    }

    for (final crew in credits.crew ?? const <SeerrCrew>[]) {
      addPerson(
        id: crew.id,
        name: crew.name ?? '',
        role: (crew.job?.trim().isEmpty ?? true) ? crew.department : crew.job,
        profileUrl: crew.profileUrl,
        type: _mapCrewKind(crew.job),
      );
    }

    return people;
  }

  PersonKind _mapCrewKind(String? job) {
    final normalized = job?.toLowerCase().trim();
    if (normalized == null || normalized.isEmpty) return PersonKind.unknown;
    if (normalized.contains('director')) return PersonKind.director;
    if (normalized.contains('producer')) return PersonKind.producer;
    if (normalized.contains('writer') || normalized.contains('screenplay') || normalized.contains('story')) {
      return PersonKind.writer;
    }
    if (normalized.contains('composer') || normalized.contains('music')) return PersonKind.composer;
    return PersonKind.unknown;
  }

  Future<void> toggleSeasonExpanded(int seasonNumber) async {
    final currentExpanded = state.expandedSeasons[seasonNumber] ?? false;
    final newExpanded = !currentExpanded;

    final updatedExpanded = Map<int, bool>.from(state.expandedSeasons);
    updatedExpanded[seasonNumber] = newExpanded;
    state = state.copyWith(expandedSeasons: updatedExpanded);

    if (newExpanded && !state.episodesCache.containsKey(seasonNumber)) {
      await _fetchSeasonEpisodes(seasonNumber);
    }
  }

  Future<void> _fetchSeasonEpisodes(int seasonNumber) async {
    final tvId = state.poster?.tmdbId ?? state.tmdbId;
    if (tvId == null) return;

    try {
      final response = await api.seasonDetails(
        tvId: tvId,
        seasonNumber: seasonNumber,
      );
      if (!ref.mounted) return;

      if (response.isSuccessful && response.body != null) {
        final episodes = response.body!.episodes ?? const <SeerrEpisode>[];
        final updatedCache = Map<int, List<SeerrEpisode>>.from(state.episodesCache);
        updatedCache[seasonNumber] = episodes;
        state = state.copyWith(episodesCache: updatedCache);
      }
    } catch (_) {
      // Leave season empty on transient failure so user can collapse/re-expand to retry.
    }
  }

  Future<void> approveRequest(int requestId) async {
    final response = await api.approveRequest(requestId: requestId);
    if (!ref.mounted) return;
    if (response.isSuccessful) {
      await fetch();
    }
  }

  Future<void> declineRequest(int requestId) async {
    final response = await api.declineRequest(requestId: requestId);
    if (!ref.mounted) return;
    if (response.isSuccessful) {
      await fetch();
    }
  }

  Future<void> deleteRequest(int requestId) async {
    final response = await api.deleteRequest(requestId: requestId);
    if (!ref.mounted) return;
    if (response.isSuccessful) {
      await fetch();
    }
  }
}

@Freezed(copyWith: true)
abstract class SeerrDetailsModel with _$SeerrDetailsModel {
  const SeerrDetailsModel._();

  const factory SeerrDetailsModel({
    int? tmdbId,
    SeerrMediaType? mediaType,
    SeerrDashboardPosterModel? poster,
    @Default([]) List<SeerrGenre> genres,
    double? voteAverage,
    String? contentRating,
    String? releaseDate,
    @Default([]) List<SeerrDashboardPosterModel> recommended,
    @Default([]) List<SeerrDashboardPosterModel> similar,
    @Default([]) List<Person> people,
    @Default({}) Map<int, SeerrMediaStatus> seasonStatuses,
    SeerrUserModel? currentUser,
    @Default({}) Map<int, bool> expandedSeasons,
    @Default({}) Map<int, List<SeerrEpisode>> episodesCache,
    @Default([]) List<SeerrRelatedVideo> relatedVideos,
    SeerrExternalIds? externalIds,
    SeerrRatingsResponse? ratings,
  }) = _SeerrDetailsModel;

  bool get isTv => mediaType == SeerrMediaType.tvshow;

  bool? get hasRequestPermission {
    final user = currentUser;
    if (user == null) return null;
    return user.canRequestMedia(isTv: isTv);
  }

  List<ExternalUrls> buildExternalUrls() {
    final poster = this.poster;
    final state = this;
    if (poster == null) return [];

    final urls = <ExternalUrls>[];
    final tmdbId = poster.tmdbId;
    final imdbId = state.externalIds?.imdbId;
    final tvdbId = poster.mediaInfo?.tvdbId;
    final rtUrl = state.ratings?.rt?.url;

    void addUrl(String name, String? url) {
      if (url == null || url.isEmpty) return;
      urls.add(ExternalUrls(name: name, url: url));
    }

    addUrl('TMDB', 'https://www.themoviedb.org/${isTv ? 'tv' : 'movie'}/$tmdbId');
    addUrl('IMDb', imdbId != null ? 'https://www.imdb.com/title/$imdbId' : null);
    addUrl('Trakt',
        imdbId != null ? 'https://trakt.tv/search/imdb/$imdbId?source=imdb' : 'https://trakt.tv/search/tmdb/$tmdbId');
    addUrl('TVDB', tvdbId != null ? 'https://www.thetvdb.com/?tab=series&id=$tvdbId' : null);
    addUrl('Rotten Tomatoes', rtUrl);
    return urls;
  }

  SeerrRelatedVideo? get officialTrailer {
    if (relatedVideos.isEmpty) return null;

    final trailers = relatedVideos
        .where(
          (video) => (video.type ?? '').toLowerCase() == 'trailer',
        )
        .toList(growable: false);

    for (final trailer in trailers) {
      if ((trailer.name ?? '').toLowerCase().contains('official')) {
        return trailer;
      }
    }

    if (trailers.isNotEmpty) {
      return trailers.first;
    }

    return relatedVideos.first;
  }

  String? get officialTrailerUrl {
    final trailer = officialTrailer;
    final url = trailer?.url;
    if (url == null || url.isEmpty) return null;
    return url;
  }

  bool get hasTrailerAction => (officialTrailerUrl ?? '').isNotEmpty;

  List<ExternalUrls> buildRelatedVideoUrls() {
    final urls = <ExternalUrls>[];

    for (var i = 0; i < relatedVideos.length; i++) {
      final video = relatedVideos[i];
      final url = video.url;
      if (url == null || url.isEmpty) continue;

      final videoName = video.name?.trim() ?? '';
      final videoType = video.type?.trim() ?? '';
      final label = videoName.isNotEmpty ? videoName : (videoType.isNotEmpty ? videoType : 'Video ${i + 1}');

      urls.add(ExternalUrls(name: label, url: url));
    }

    return urls;
  }

  bool isRequestedAlready(int seasonNumber) {
    final status = seasonStatuses[seasonNumber];
    return status != null && status.isKnown && status != SeerrMediaStatus.deleted;
  }
}
