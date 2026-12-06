import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_service_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

part 'seerr_dashboard_provider.g.dart';

@riverpod
class SeerrDashboard extends _$SeerrDashboard {
  int _generation = 0;

  @override
  SeerrDashboardModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
    ++_generation;
    return const SeerrDashboardModel();
  }

  SeerrService get api => ref.read(seerrApiProvider);

  Future<void> fetchDashboard() async {
    final generation = _generation;
    final creds = ref.read(userProvider)?.seerrCredentials;
    if (!SeerrHelpers.isConfigured(creds)) {
      if (ref.mounted && generation == _generation) {
        state = const SeerrDashboardModel();
      }
      return;
    }
    if (ref.read(offlineStateProvider)) return;

    await ref.read(seerrUserProvider.notifier).refreshUser();
    if (!ref.mounted || generation != _generation) return;

    await Future.wait([
      fetchRecentlyAdded(),
      fetchRecentRequests(),
      fetchTrending(),
      fetchPopularMovies(),
      fetchPopularSeries(),
      fetchExpectedMovies(),
      fetchExpectedSeries(),
    ]);
  }

  Future<void> fetchRecentlyAdded() async {
    final generation = _generation;
    try {
      final user = ref.read(seerrUserProvider);
      if (user != null && !user.canViewRecent) {
        if (ref.mounted && generation == _generation) {
          state = state.copyWith(recentlyAdded: const []);
        }
        return;
      }

      final response = await api.media(
        filter: MediaFilter.allavailable,
        take: 10,
        sort: MediaSort.mediaadded,
        skip: 0,
      );
      if (!ref.mounted || generation != _generation) return;
      if (!response.isSuccessful || response.body == null) return;

      final media = response.body?.results ?? const <SeerrMedia>[];
      final posters = await _postersFrom(media, _posterForMedia);
      if (!ref.mounted || generation != _generation) return;

      state = state.copyWith(recentlyAdded: posters);
    } catch (_) {
      return;
    }
  }

  Future<void> fetchRecentRequests() async {
    final generation = _generation;
    try {
      final response = await api.listRequests(
        filter: RequestFilter.all,
        take: 10,
        skip: 0,
        sort: RequestSort.modified,
        sortDirection: SortDirection.desc,
      );
      if (!ref.mounted || generation != _generation) return;
      if (!response.isSuccessful || response.body == null) return;

      final requests = response.body?.results ?? const <SeerrMediaRequest>[];
      final items = await _postersFrom(requests, _posterForRequest);
      if (!ref.mounted || generation != _generation) return;

      state = state.copyWith(recentRequests: items);
    } catch (_) {
      return;
    }
  }

  Future<void> fetchTrending() async =>
      _safeSet(() => api.discoverTrending(), (items) => state.copyWith(trending: items));

  Future<void> fetchPopularMovies() async =>
      _safeSet(() => api.discoverPopularMovies(), (items) => state.copyWith(popularMovies: items));

  Future<void> fetchPopularSeries() async =>
      _safeSet(() => api.discoverPopularSeries(), (items) => state.copyWith(popularSeries: items));

  Future<void> fetchExpectedMovies() async =>
      _safeSet(() => api.discoverExpectedMovies(), (items) => state.copyWith(expectedMovies: items));

  Future<void> fetchExpectedSeries() async =>
      _safeSet(() => api.discoverExpectedSeries(), (items) => state.copyWith(expectedSeries: items));

  SeerrMediaType? _mediaTypeForMedia(SeerrMedia media) {
    final parsed = SeerrMediaType.tryFromString(media.mediaType);
    if (parsed == SeerrMediaType.movie || parsed == SeerrMediaType.tvshow) {
      return parsed;
    }
    if (media.tvdbId != null) return SeerrMediaType.tvshow;
    return null;
  }

  Future<SeerrDashboardPosterModel?> _posterForMedia(SeerrMedia media) async {
    final tmdbId = media.tmdbId;
    final tvdbId = media.tvdbId;
    if (tmdbId == null && tvdbId == null) return null;
    return api.fetchDashboardPosterFromIds(
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      mediaType: _mediaTypeForMedia(media),
    );
  }

  Future<SeerrDashboardPosterModel?> _posterForRequest(SeerrMediaRequest request) async {
    final media = request.media;
    if (media == null) return null;
    final tmdbId = media.tmdbId;
    final tvdbId = media.tvdbId;
    if (tmdbId == null && tvdbId == null) return null;

    final poster = await api.fetchDashboardPosterFromIds(
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      mediaType: _mediaTypeForMedia(media),
    );
    if (poster == null || !ref.mounted) return null;

    List<int>? requestedSeasons = request.seasons?.whereType<int>().toList(growable: false);
    if ((requestedSeasons == null || requestedSeasons.isEmpty) && poster.mediaInfo?.seasons != null) {
      final matched = poster.mediaInfo!.seasons!
          .where((season) => season.seasonNumber != null && request.seasons?.contains(season.seasonNumber) == true)
          .map((season) => season.seasonNumber!)
          .toList(growable: false);
      if (matched.isNotEmpty) {
        requestedSeasons = matched;
      }
    }

    final creds = ref.read(userProvider)?.seerrCredentials;
    final processedUser = SeerrHelpers.resolveUserAvatar(request.requestedBy, creds);

    return poster.copyWith(
      requestStatus: request.requestStatus.isKnown ? request.requestStatus : null,
      requestedBy: processedUser,
      requestedSeasons: requestedSeasons,
    );
  }

  Future<void> _safeSet(
    Future<List<SeerrDashboardPosterModel>> Function() load,
    SeerrDashboardModel Function(List<SeerrDashboardPosterModel>) apply,
  ) async {
    final generation = _generation;
    try {
      final items = await load();
      if (!ref.mounted || generation != _generation) return;
      state = apply(items);
    } catch (_) {
      return;
    }
  }

  Future<List<SeerrDashboardPosterModel>> _postersFrom<T>(
    Iterable<T> items,
    Future<SeerrDashboardPosterModel?> Function(T item) mapper,
  ) async {
    final futures = items.map((item) async {
      try {
        return await mapper(item);
      } catch (_) {
        return null;
      }
    }).toList();
    final results = await Future.wait(futures);
    return results.whereType<SeerrDashboardPosterModel>().toList(growable: false);
  }

  void clear() {
    ++_generation;
    state = const SeerrDashboardModel();
  }
}
