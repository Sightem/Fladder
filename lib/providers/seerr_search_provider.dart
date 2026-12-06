import 'package:chopper/chopper.dart' show Response;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/map_bool_helper.dart';

part 'seerr_search_provider.freezed.dart';
part 'seerr_search_provider.g.dart';

@riverpod
class SeerrSearch extends _$SeerrSearch {
  int _modeToken = 0;
  int _searchToken = 0;

  @override
  SeerrSearchModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
    ++_modeToken;
    ++_searchToken;
    return SeerrSearchModel();
  }

  /// Runs initial region fetch, optional mode switch, optional year filter,
  /// and initial submit sequentially to prevent startup race conditions.
  Future<void> initializeAndSubmit({
    SeerrSearchMode? mode,
    int? yearGte,
  }) async {
    await init();
    if (!ref.mounted) return;
    if (mode != null && mode != state.searchMode) {
      await setSearchMode(mode);
      if (!ref.mounted) return;
    }
    if (yearGte != null) {
      setYearRangeWithoutSubmit(minYear: yearGte);
    }
    if (state.searchMode != SeerrSearchMode.search || state.query.isNotEmpty) {
      await submit();
    }
  }

  Future<void> init() async {
    if (state.initialized) return;

    state = state.copyWith(isLoading: true);

    try {
      final api = ref.read(seerrApiProvider);

      final watchRegionsResponse = await api.getWatchProviderRegions();
      if (!ref.mounted) return;
      final watchRegions = watchRegionsResponse.body ?? const <SeerrWatchProviderRegion>[];

      final currentUser = ref.read(seerrUserProvider);
      final defaultWatchRegion = currentUser?.settings?.discoverRegion ?? 'US';

      state = state.copyWith(
        watchProviderRegions: watchRegions,
        filters: state.filters.copyWith(watchRegion: defaultWatchRegion),
        initialized: true,
        isLoading: false,
      );
    } catch (_) {
      if (ref.mounted) state = state.copyWith(isLoading: false, initialized: true);
    }
  }

  Future<void> setSearchMode(SeerrSearchMode mode) async {
    final modeToken = ++_modeToken;
    ++_searchToken;
    final query = mode != SeerrSearchMode.search ? '' : state.query;

    state = state.copyWith(
      searchMode: mode,
      query: query,
      currentPage: 1,
      totalPages: null,
      results: const [],
      isLoading: mode == SeerrSearchMode.discoverMovies || mode == SeerrSearchMode.discoverTv,
      isLoadingMore: false,
    );

    (Map<SeerrGenre, bool>, Map<SeerrWatchProvider, bool>, Map<SeerrCertification, bool>) currentFilters =
        (const <SeerrGenre, bool>{}, const <SeerrWatchProvider, bool>{}, const <SeerrCertification, bool>{});

    if (mode == SeerrSearchMode.discoverMovies) {
      currentFilters = await _fetchMovieData();
    } else if (mode == SeerrSearchMode.discoverTv) {
      currentFilters = await _fetchTvData();
    }
    if (!ref.mounted || modeToken != _modeToken) return;

    state = state.copyWith(
      searchMode: mode,
      query: query,
      currentPage: 1,
      totalPages: null,
      results: const [],
      isLoading: false,
      genres: currentFilters.$1,
      watchProviders: currentFilters.$2,
      certifications: currentFilters.$3,
      filters: state.filters.copyWith(
        genres: currentFilters.$1,
        watchProviders: currentFilters.$2,
        certifications: currentFilters.$3,
      ),
    );
  }

  void setQuery(String value) {
    state = state.copyWith(query: value);
  }

  Future<void> submit([String? value]) async {
    final token = ++_searchToken;
    final query = (value ?? state.query);

    if (query.isNotEmpty && state.searchMode != SeerrSearchMode.search) {
      state = state.copyWith(searchMode: SeerrSearchMode.search);
    }

    state = state.copyWith(query: query, currentPage: 1, totalPages: null, isLoadingMore: false);

    if (state.searchMode == SeerrSearchMode.search && query.trim().isEmpty) {
      state = state.copyWith(results: const [], isLoading: false);
      return;
    }

    state = state.copyWith(isLoading: true);
    await _fetchResults(page: 1, isLoadingMore: false, token: token);
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || state.totalPages == null || state.currentPage >= state.totalPages!) {
      return;
    }

    final token = _searchToken;
    state = state.copyWith(isLoadingMore: true);
    await _fetchResults(page: state.currentPage + 1, isLoadingMore: true, token: token);
  }

  List<SeerrDashboardPosterModel> _dedupePosters(
    List<SeerrDashboardPosterModel> existing,
    List<SeerrDashboardPosterModel> incoming,
  ) {
    final seenIds = <String>{for (final item in existing) item.id};
    final merged = <SeerrDashboardPosterModel>[...existing];
    for (final item in incoming) {
      if (seenIds.add(item.id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> _fetchResults({
    required int page,
    required bool isLoadingMore,
    required int token,
  }) async {
    try {
      final api = ref.read(seerrApiProvider);
      final items = <SeerrDashboardPosterModel>[];
      int? totalPages;

      switch (state.searchMode) {
        case SeerrSearchMode.search:
          final response = await api.search(query: state.query, page: page);
          final results = response.body?.results ?? const <SeerrDiscoverItem>[];
          totalPages = response.body?.totalPages;
          for (final result in results) {
            final poster = api.posterFromDiscoverItem(result);
            if (poster != null) items.add(poster);
          }
          break;

        case SeerrSearchMode.trending:
          final response = await api.discoverTrendingPaged(page: page);
          final results = response.body?.results ?? const <SeerrDiscoverItem>[];
          totalPages = response.body?.totalPages;
          for (final result in results) {
            final poster = api.posterFromDiscoverItem(result);
            if (poster != null) items.add(poster);
          }
          break;

        case SeerrSearchMode.discoverMovies:
          final codes = _buildCertificationFilter();
          final response = await api.discoverMovies(
            page: page,
            sortBy: state.filters.sortBy.valueForMode(SeerrSearchMode.discoverMovies),
            genre: _getGenreIds(),
            studio: state.filters.studio?.id,
            primaryReleaseDateGte: _getYearGte(),
            primaryReleaseDateLte: _getYearLte(),
            voteAverageGte: state.filters.voteAverageGte,
            voteAverageLte: state.filters.voteAverageLte,
            withRuntimeGte: state.filters.runtimeGte,
            withRuntimeLte: state.filters.runtimeLte,
            watchRegion: state.filters.watchRegion,
            watchProviders: _getWatchProviderIds(),
            certification: codes,
            certificationCountry: state.filters.watchRegion ?? 'US',
            certificationMode: codes != null ? 'exact' : null,
          );
          final results = response.body?.results ?? const <SeerrDiscoverItem>[];
          totalPages = response.body?.totalPages;
          for (final result in results) {
            final poster = api.posterFromDiscoverItem(result);
            if (poster != null) items.add(poster);
          }
          break;

        case SeerrSearchMode.discoverTv:
          final response = await api.discoverTv(
            page: page,
            sortBy: state.filters.sortBy.valueForMode(SeerrSearchMode.discoverTv),
            genre: _getGenreIds(),
            firstAirDateGte: _getYearGte(),
            firstAirDateLte: _getYearLte(),
            voteAverageGte: state.filters.voteAverageGte,
            voteAverageLte: state.filters.voteAverageLte,
            watchRegion: state.filters.watchRegion,
            watchProviders: _getWatchProviderIds(),
          );
          final results = response.body?.results ?? const <SeerrDiscoverItem>[];
          totalPages = response.body?.totalPages;
          for (final result in results) {
            final poster = api.posterFromDiscoverItem(result);
            if (poster != null) items.add(poster);
          }
          break;
      }

      if (!ref.mounted || token != _searchToken) return;
      if (isLoadingMore) {
        state = state.copyWith(
          results: _dedupePosters(state.results, items),
          currentPage: page,
          totalPages: totalPages ?? state.totalPages,
          isLoadingMore: false,
        );
      } else {
        state = state.copyWith(
          results: _dedupePosters(const <SeerrDashboardPosterModel>[], items),
          isLoading: false,
          currentPage: page,
          totalPages: totalPages,
        );
      }
    } catch (_) {
      if (!ref.mounted || token != _searchToken) return;
      if (isLoadingMore) {
        state = state.copyWith(isLoadingMore: false);
      } else {
        state = state.copyWith(results: const [], isLoading: false);
      }
    }
  }

  void setGenres(Map<SeerrGenre, bool> genres) {
    state = state.copyWith(
      genres: genres,
      filters: state.filters.copyWith(genres: genres),
    );
  }

  List<SeerrCertification> _certificationsForRegion(
    SeerrCertificationsResponse? response,
    String? region,
  ) {
    final certsMap = response?.certifications;
    if (certsMap == null || certsMap.isEmpty) return const [];
    final normalized = (region ?? 'US').toUpperCase();
    return certsMap[normalized] ?? certsMap['US'] ?? const [];
  }

  Future<(Map<SeerrGenre, bool>, Map<SeerrWatchProvider, bool>, Map<SeerrCertification, bool>)>
      _fetchMovieData() async {
    try {
      final api = ref.read(seerrApiProvider);
      final region = state.filters.watchRegion;
      final responses = await Future.wait<Response<dynamic>>([
        api.getMovieGenres(),
        api.getMovieWatchProviders(watchRegion: region),
        api.getMovieCertifications(),
      ]);
      if (!ref.mounted) {
        return (const <SeerrGenre, bool>{}, const <SeerrWatchProvider, bool>{}, const <SeerrCertification, bool>{});
      }

      final movieGenres = (responses[0].body as List<SeerrGenre>?) ?? const <SeerrGenre>[];
      final movieWatchProviders = (responses[1].body as List<SeerrWatchProvider>?) ?? const <SeerrWatchProvider>[];
      final movieCertifications = _certificationsForRegion(
        responses[2].body as SeerrCertificationsResponse?,
        region,
      );

      final movieGenresMap = <SeerrGenre, bool>{for (final genre in movieGenres) genre: false};
      final movieWatchProvidersMap = <SeerrWatchProvider, bool>{
        for (final provider in movieWatchProviders) provider: false,
      };
      final movieCertificationsMap = <SeerrCertification, bool>{
        for (final cert in movieCertifications) cert: false,
      };

      return (movieGenresMap, movieWatchProvidersMap, movieCertificationsMap);
    } catch (_) {
      if (ref.mounted) state = state.copyWith(isLoading: false);
      return (const <SeerrGenre, bool>{}, const <SeerrWatchProvider, bool>{}, const <SeerrCertification, bool>{});
    }
  }

  Future<(Map<SeerrGenre, bool>, Map<SeerrWatchProvider, bool>, Map<SeerrCertification, bool>)> _fetchTvData() async {
    try {
      final api = ref.read(seerrApiProvider);
      final region = state.filters.watchRegion;
      final responses = await Future.wait<Response<dynamic>>([
        api.getTvGenres(),
        api.getTvWatchProviders(watchRegion: region),
      ]);
      if (!ref.mounted) {
        return (const <SeerrGenre, bool>{}, const <SeerrWatchProvider, bool>{}, const <SeerrCertification, bool>{});
      }

      final tvGenres = (responses[0].body as List<SeerrGenre>?) ?? const <SeerrGenre>[];
      final tvWatchProviders = (responses[1].body as List<SeerrWatchProvider>?) ?? const <SeerrWatchProvider>[];

      final tvGenresMap = <SeerrGenre, bool>{for (final genre in tvGenres) genre: false};
      final tvWatchProvidersMap = <SeerrWatchProvider, bool>{
        for (final provider in tvWatchProviders) provider: false,
      };

      return (tvGenresMap, tvWatchProvidersMap, const <SeerrCertification, bool>{});
    } catch (_) {
      if (ref.mounted) state = state.copyWith(isLoading: false);
      return (const <SeerrGenre, bool>{}, const <SeerrWatchProvider, bool>{}, const <SeerrCertification, bool>{});
    }
  }

  Future<void> setYearRange({int? minYear, int? maxYear}) async {
    _setYearRange(minYear: minYear, maxYear: maxYear);
    await submit();
  }

  void setYearRangeWithoutSubmit({int? minYear, int? maxYear}) {
    _setYearRange(minYear: minYear, maxYear: maxYear);
  }

  void _setYearRange({int? minYear, int? maxYear}) {
    state = state.copyWith(
      filters: state.filters.copyWith(yearGte: minYear, yearLte: maxYear),
    );
  }

  Future<void> setWatchRegion(String? watchRegion) async {
    await _setWatchRegionInternal(watchRegion, withSubmit: true);
  }

  Future<void> setWatchRegionWithoutSubmit(String? watchRegion) async {
    await _setWatchRegionInternal(watchRegion, withSubmit: false);
  }

  Future<void> _setWatchRegionInternal(String? watchRegion, {required bool withSubmit}) async {
    final targetRegion = (watchRegion ?? 'US').toUpperCase();
    if (state.filters.watchRegion == targetRegion) return;

    final modeToken = ++_modeToken;
    state = state.copyWith(isLoading: true);

    try {
      final api = ref.read(seerrApiProvider);

      if (state.searchMode == SeerrSearchMode.discoverMovies && state.genres.isNotEmpty) {
        final responses = await Future.wait<Response<dynamic>>([
          api.getMovieWatchProviders(watchRegion: targetRegion),
          api.getMovieCertifications(),
        ]);
        if (!ref.mounted || modeToken != _modeToken) return;

        final movieWatchProviders = (responses[0].body as List<SeerrWatchProvider>?) ?? const <SeerrWatchProvider>[];
        final movieCertifications = _certificationsForRegion(
          responses[1].body as SeerrCertificationsResponse?,
          targetRegion,
        );

        final movieWatchProvidersMap = <SeerrWatchProvider, bool>{
          for (final provider in movieWatchProviders) provider: false,
        };
        final movieCertificationsMap = <SeerrCertification, bool>{
          for (final cert in movieCertifications) cert: false,
        };

        state = state.copyWith(
          filters: state.filters.copyWith(
            watchRegion: targetRegion,
            watchProviders: movieWatchProvidersMap,
            certifications: movieCertificationsMap,
          ),
          watchProviders: movieWatchProvidersMap,
          certifications: movieCertificationsMap,
        );
      } else if (state.searchMode == SeerrSearchMode.discoverTv && state.genres.isNotEmpty) {
        final tvWatchProvidersResponse = await api.getTvWatchProviders(watchRegion: targetRegion);
        if (!ref.mounted || modeToken != _modeToken) return;
        final tvWatchProviders = tvWatchProvidersResponse.body ?? const <SeerrWatchProvider>[];

        final tvWatchProvidersMap = <SeerrWatchProvider, bool>{
          for (final provider in tvWatchProviders) provider: false,
        };

        state = state.copyWith(
          filters: state.filters.copyWith(
            watchRegion: targetRegion,
            watchProviders: tvWatchProvidersMap,
          ),
          watchProviders: tvWatchProvidersMap,
        );
      } else {
        state = state.copyWith(
          filters: state.filters.copyWith(watchRegion: targetRegion),
        );
      }

      if (withSubmit) {
        await submit();
      } else {
        state = state.copyWith(isLoading: false);
      }
    } catch (_) {
      if (ref.mounted && modeToken == _modeToken) state = state.copyWith(isLoading: false);
    }
  }

  void setWatchProviders(Map<SeerrWatchProvider, bool> providers) {
    state = state.copyWith(
      watchProviders: providers,
      filters: state.filters.copyWith(watchProviders: providers),
    );
  }

  void setCertifications(Map<SeerrCertification, bool> certs) {
    state = state.copyWith(
      certifications: certs,
      filters: state.filters.copyWith(certifications: certs),
    );
  }

  void setStudio(SeerrCompany? studio) {
    state = state.copyWith(
      filters: state.filters.copyWith(studio: studio),
    );
  }

  void setVoteAverageRange(double? min, double? max) {
    state = state.copyWith(
      filters: state.filters.copyWith(
        voteAverageGte: min,
        voteAverageLte: max,
      ),
    );
  }

  void setRuntimeRange(int? min, int? max) {
    state = state.copyWith(
      filters: state.filters.copyWith(
        runtimeGte: min,
        runtimeLte: max,
      ),
    );
  }

  void setSortBy(SeerrSortBy sortBy) {
    state = state.copyWith(
      filters: state.filters.copyWith(sortBy: sortBy),
    );
  }

  String? _buildCertificationFilter() {
    final selected = state.filters.certifications.entries.where((e) => e.value).map((e) => e.key).toList()
      ..sort((a, b) => (a.order ?? 0).compareTo(b.order ?? 0));
    final codes = selected.map((c) => c.certification).whereType<String>().toList();
    if (codes.isEmpty) return null;
    return codes.join('|');
  }

  void clearFilters() {
    final clearedGenres = state.genres.setAll(false);
    final clearedWatchProviders = state.watchProviders.setAll(false);
    final clearedCertifications = state.certifications.setAll(false);

    state = state.copyWith(
      genres: clearedGenres,
      watchProviders: clearedWatchProviders,
      certifications: clearedCertifications,
      filters: SeerrFilterModel(
        genres: clearedGenres,
        watchProviders: clearedWatchProviders,
        certifications: clearedCertifications,
        watchRegion: state.filters.watchRegion,
        studio: null,
      ),
    );
  }

  String? _getGenreIds() {
    final selected = state.filters.genres.included.map((g) => g.id).whereType<int>().toList();
    return selected.isEmpty ? null : selected.join(',');
  }

  String? _getWatchProviderIds() {
    final selected = state.filters.watchProviders.included.map((p) => p.providerId).whereType<int>().toList();
    return selected.isEmpty ? null : selected.join('|');
  }

  String? _getYearGte() {
    final minYear = state.filters.yearGte;
    if (minYear == null) return null;
    return '$minYear-01-01';
  }

  String? _getYearLte() {
    final maxYear = state.filters.yearLte;
    if (maxYear == null) return null;
    return '$maxYear-12-31';
  }
}

@Freezed(copyWith: true)
abstract class SeerrSearchModel with _$SeerrSearchModel {
  const SeerrSearchModel._();

  factory SeerrSearchModel({
    @Default("") String query,
    @Default([]) List<SeerrDashboardPosterModel> results,
    @Default(false) bool isLoading,
    @Default(false) bool isLoadingMore,
    @Default(false) bool initialized,
    @Default(SeerrSearchMode.search) SeerrSearchMode searchMode,
    @Default(SeerrFilterModel()) SeerrFilterModel filters,
    @Default(1) int currentPage,
    @Default([]) List<SeerrWatchProviderRegion> watchProviderRegions,
    @Default({}) Map<SeerrGenre, bool> genres,
    @Default({}) Map<SeerrWatchProvider, bool> watchProviders,
    @Default({}) Map<SeerrCertification, bool> certifications,
    int? totalPages,
  }) = _SeerrSearchModel;

  bool get canLoadMore => !isLoading && !isLoadingMore && totalPages != null && currentPage < totalPages!;

  bool get hasFilters =>
      filters.genres.values.any((v) => v) ||
      filters.watchProviders.values.any((v) => v) ||
      filters.certifications.values.any((v) => v) ||
      filters.yearGte != null ||
      filters.yearLte != null ||
      filters.voteAverageGte != null ||
      filters.voteAverageLte != null ||
      filters.runtimeGte != null ||
      filters.runtimeLte != null ||
      filters.studio != null;
}
