import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_extended_api.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

final seerrExtendedApiProvider = Provider<SeerrExtendedApi>((Ref ref) {
  final transport = ref.watch(seerrTransportProvider);
  return SeerrExtendedApi(
    readCredentials: () => ref.read(userProvider)?.seerrCredentials,
    transport: transport,
  );
});

class SeerrDashboardSummaryState {
  final SeerrIssueCount? issueCount;
  final SeerrRequestCount? requestCount;
  final List<SeerrDashboardPosterModel> watchlist;
  final bool isLoading;

  const SeerrDashboardSummaryState({
    this.issueCount,
    this.requestCount,
    this.watchlist = const [],
    this.isLoading = false,
  });

  SeerrDashboardSummaryState copyWith({
    SeerrIssueCount? issueCount,
    bool clearIssueCount = false,
    SeerrRequestCount? requestCount,
    bool clearRequestCount = false,
    List<SeerrDashboardPosterModel>? watchlist,
    bool? isLoading,
  }) {
    return SeerrDashboardSummaryState(
      issueCount: clearIssueCount ? null : (issueCount ?? this.issueCount),
      requestCount: clearRequestCount ? null : (requestCount ?? this.requestCount),
      watchlist: watchlist ?? this.watchlist,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

final seerrDashboardSummaryProvider =
    StateNotifierProvider<SeerrDashboardSummaryNotifier, SeerrDashboardSummaryState>((Ref ref) {
  final api = ref.watch(seerrExtendedApiProvider);
  return SeerrDashboardSummaryNotifier(ref, api);
});

class SeerrDashboardSummaryNotifier extends StateNotifier<SeerrDashboardSummaryState> {
  SeerrDashboardSummaryNotifier(this.ref, this._api) : super(const SeerrDashboardSummaryState());

  final Ref ref;
  final SeerrExtendedApi _api;

  int _refreshToken = 0;
  final Set<String> _watchlistInFlight = <String>{};

  Future<void> refresh({bool includeWatchlist = true}) async {
    final token = ++_refreshToken;
    final creds = ref.read(userProvider)?.seerrCredentials;
    final isOffline = ref.read(offlineStateProvider);
    if (!SeerrHelpers.isConfigured(creds) || isOffline) {
      if (mounted && !SeerrHelpers.isConfigured(creds)) {
        state = const SeerrDashboardSummaryState();
      }
      return;
    }

    if (mounted) state = state.copyWith(isLoading: true);

    final user = ref.read(seerrUserProvider);
    final canViewIssues = user == null ||
        user.hasPermission(SeerrPermission.viewIssues) ||
        user.hasPermission(SeerrPermission.manageIssues) ||
        user.hasPermission(SeerrPermission.createIssues);
    final canViewWatchlist = user == null || user.hasPermission(SeerrPermission.watchlistView);

    SeerrIssueCount? issueCount = canViewIssues ? state.issueCount : null;
    SeerrRequestCount? requestCount = state.requestCount;
    List<SeerrDashboardPosterModel> watchlist = canViewWatchlist ? state.watchlist : const <SeerrDashboardPosterModel>[];

    final futures = <Future<void>>[
      if (canViewIssues)
        _api.getIssueCount().then((SeerrIssueCount count) {
          issueCount = count;
        }).catchError((Object _) {}),
      _api.getRequestCount().then((SeerrRequestCount count) {
        requestCount = count;
      }).catchError((Object _) {}),
      if (includeWatchlist && canViewWatchlist)
        _api.getWatchlist().then((List<SeerrDashboardPosterModel> items) {
          watchlist = items;
        }).catchError((Object _) {}),
    ];

    await Future.wait(futures);
    if (!mounted || token != _refreshToken) return;

    state = state.copyWith(
      issueCount: issueCount,
      clearIssueCount: !canViewIssues,
      requestCount: requestCount,
      watchlist: watchlist,
      isLoading: false,
    );
  }

  bool isInWatchlist(int tmdbId, SeerrMediaType mediaType) {
    return state.watchlist.any(
      (SeerrDashboardPosterModel item) => item.tmdbId == tmdbId && item.type == mediaType,
    );
  }

  Future<bool> toggleWatchlist(SeerrDashboardPosterModel poster) async {
    final lockKey = '${poster.type.name}_${poster.tmdbId}';
    if (_watchlistInFlight.contains(lockKey)) {
      return isInWatchlist(poster.tmdbId, poster.type);
    }
    _watchlistInFlight.add(lockKey);
    try {
      final currentlySaved = isInWatchlist(poster.tmdbId, poster.type);
      if (currentlySaved) {
        await _api.removeFromWatchlist(poster.tmdbId);
        if (mounted) {
          state = state.copyWith(
            watchlist: state.watchlist
                .where((SeerrDashboardPosterModel item) => !(item.tmdbId == poster.tmdbId && item.type == poster.type))
                .toList(growable: false),
          );
        }
        return false;
      } else {
        await _api.addToWatchlist(
          tmdbId: poster.tmdbId,
          mediaType: poster.type,
          title: poster.title,
        );
        if (mounted) {
          final deduped = state.watchlist
              .where((SeerrDashboardPosterModel item) => !(item.tmdbId == poster.tmdbId && item.type == poster.type));
          state = state.copyWith(
            watchlist: <SeerrDashboardPosterModel>[poster, ...deduped],
          );
        }
        return true;
      }
    } finally {
      _watchlistInFlight.remove(lockKey);
    }
  }

  void clear() {
    ++_refreshToken;
    state = const SeerrDashboardSummaryState();
  }
}

class SeerrIssuesScope {
  final int? mediaId;
  final int? tmdbId;
  final SeerrMediaType? mediaType;

  const SeerrIssuesScope({
    this.mediaId,
    this.tmdbId,
    this.mediaType,
  });

  bool get hasMediaFilter => mediaId != null || tmdbId != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeerrIssuesScope &&
          runtimeType == other.runtimeType &&
          mediaId == other.mediaId &&
          tmdbId == other.tmdbId &&
          mediaType == other.mediaType;

  @override
  int get hashCode => Object.hash(mediaId, tmdbId, mediaType);
}

class SeerrIssuesState {
  final SeerrIssueFilter filter;
  final bool showAllMedia;
  final List<SeerrIssue> issues;
  final Map<String, SeerrDashboardPosterModel> mediaCache;
  final bool isLoading;
  final bool isLoadingMore;
  final Set<int> busyIssueIds;
  final int currentSkip;
  final int totalResults;
  final bool hasMore;
  final String? errorMessage;

  const SeerrIssuesState({
    this.filter = SeerrIssueFilter.open,
    this.showAllMedia = false,
    this.issues = const [],
    this.mediaCache = const {},
    this.isLoading = false,
    this.isLoadingMore = false,
    this.busyIssueIds = const {},
    this.currentSkip = 0,
    this.totalResults = 0,
    this.hasMore = false,
    this.errorMessage,
  });

  SeerrIssuesState copyWith({
    SeerrIssueFilter? filter,
    bool? showAllMedia,
    List<SeerrIssue>? issues,
    Map<String, SeerrDashboardPosterModel>? mediaCache,
    bool? isLoading,
    bool? isLoadingMore,
    Set<int>? busyIssueIds,
    int? currentSkip,
    int? totalResults,
    bool? hasMore,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SeerrIssuesState(
      filter: filter ?? this.filter,
      showAllMedia: showAllMedia ?? this.showAllMedia,
      issues: issues ?? this.issues,
      mediaCache: mediaCache ?? this.mediaCache,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      busyIssueIds: busyIssueIds ?? this.busyIssueIds,
      currentSkip: currentSkip ?? this.currentSkip,
      totalResults: totalResults ?? this.totalResults,
      hasMore: hasMore ?? this.hasMore,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final seerrIssuesStateProvider =
    StateNotifierProvider.autoDispose.family<SeerrIssuesNotifier, SeerrIssuesState, SeerrIssuesScope>(
  (Ref ref, SeerrIssuesScope scope) {
    final api = ref.watch(seerrExtendedApiProvider);
    final notifier = SeerrIssuesNotifier(ref, api, scope);
    notifier.load();
    return notifier;
  },
);

class SeerrIssuesNotifier extends StateNotifier<SeerrIssuesState> {
  SeerrIssuesNotifier(this.ref, this._api, this.scope) : super(const SeerrIssuesState());

  final Ref ref;
  final SeerrExtendedApi _api;
  final SeerrIssuesScope scope;

  static const int _defaultPageSize = 20;
  static const int _filteredPageSize = 50;

  int _requestToken = 0;

  int get _pageSize => (scope.hasMediaFilter && !state.showAllMedia) ? _filteredPageSize : _defaultPageSize;

  static SeerrMediaType? _mediaTypeOf(SeerrMedia? media) {
    if (media == null) return null;
    final parsed = SeerrMediaType.tryFromString(media.mediaType);
    if (parsed == SeerrMediaType.movie || parsed == SeerrMediaType.tvshow) return parsed;
    if (media.tvdbId != null) return SeerrMediaType.tvshow;
    return null;
  }

  List<SeerrIssue> filteredIssues() {
    if (!scope.hasMediaFilter || state.showAllMedia) return state.issues;
    return state.issues.where((SeerrIssue issue) {
      if (scope.mediaId != null && issue.media?.id == scope.mediaId) return true;
      if (scope.tmdbId != null && issue.media?.tmdbId == scope.tmdbId) {
        if (scope.mediaType == null) return true;
        final issueType = _mediaTypeOf(issue.media);
        return issueType == null || issueType == scope.mediaType;
      }
      return false;
    }).toList(growable: false);
  }

  String? mediaCacheKey(SeerrMedia? media) {
    final tmdbId = media?.tmdbId;
    if (media == null || tmdbId == null) return null;
    final rawType = media.mediaType?.toLowerCase();
    final isTv = rawType == 'tv' || rawType == 'tvshow' || (rawType == null && media.tvdbId != null);
    return '${isTv ? 'tv' : 'movie'}_$tmdbId';
  }

  List<SeerrIssue> _mergeUniqueIssues(List<SeerrIssue> existing, List<SeerrIssue> incoming) {
    final seenIds = <int>{for (final item in existing) item.id};
    final merged = <SeerrIssue>[...existing];
    for (final item in incoming) {
      if (seenIds.add(item.id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<void> load() async {
    final token = ++_requestToken;
    final activeFilter = state.filter;
    final pageSize = _pageSize;

    if (mounted) {
      state = state.copyWith(isLoading: true, isLoadingMore: false, clearError: true);
    }

    try {
      final response = await _api.getIssues(
        take: pageSize,
        skip: 0,
        filter: activeFilter.value,
      );
      if (!mounted || token != _requestToken) return;

      final uniqueResults = _mergeUniqueIssues(const <SeerrIssue>[], response.results);
      final total = response.pageInfo?.results ?? uniqueResults.length;
      final fetchedCount = response.results.length;
      final hasMore = fetchedCount > 0 && fetchedCount < total;

      state = state.copyWith(
        issues: uniqueResults,
        currentSkip: fetchedCount,
        totalResults: total,
        hasMore: hasMore,
        isLoading: false,
      );

      await _resolvePostersForIssues(uniqueResults, token);
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final token = _requestToken;
    final activeFilter = state.filter;
    final pageSize = _pageSize;
    final requestedSkip = state.currentSkip;

    if (mounted) state = state.copyWith(isLoadingMore: true, clearError: true);

    try {
      final response = await _api.getIssues(
        take: pageSize,
        skip: requestedSkip,
        filter: activeFilter.value,
      );
      if (!mounted || token != _requestToken) return;

      final nextSkip = requestedSkip + response.results.length;
      final combined = _mergeUniqueIssues(state.issues, response.results);
      final total = response.pageInfo?.results ?? combined.length;
      final hasMore = response.results.isNotEmpty && nextSkip < total;

      state = state.copyWith(
        issues: combined,
        currentSkip: nextSkip,
        totalResults: total,
        hasMore: hasMore,
        isLoadingMore: false,
      );

      await _resolvePostersForIssues(response.results, token);
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      state = state.copyWith(
        isLoadingMore: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> setFilter(SeerrIssueFilter filter) async {
    if (state.filter == filter) return;
    state = state.copyWith(filter: filter);
    await load();
  }

  Future<void> toggleShowAllMedia() async {
    state = state.copyWith(showAllMedia: !state.showAllMedia);
    await load();
  }

  Future<void> _resolvePostersForIssues(List<SeerrIssue> issues, int token) async {
    final pendingMedia = <String, SeerrMedia>{};
    for (final issue in issues) {
      final media = issue.media;
      final key = mediaCacheKey(media);
      if (key == null || media == null) continue;
      if (state.mediaCache.containsKey(key) || pendingMedia.containsKey(key)) continue;
      pendingMedia[key] = media;
    }
    if (pendingMedia.isEmpty) return;

    final entries = await Future.wait(
      pendingMedia.entries.map((MapEntry<String, SeerrMedia> entry) async {
        final poster = await _api.resolveMediaPoster(entry.value);
        return MapEntry<String, SeerrDashboardPosterModel?>(entry.key, poster);
      }),
    );

    if (!mounted || token != _requestToken) return;

    final updatedCache = Map<String, SeerrDashboardPosterModel>.from(state.mediaCache);
    for (final entry in entries) {
      if (entry.value != null) {
        updatedCache[entry.key] = entry.value!;
      }
    }
    state = state.copyWith(mediaCache: updatedCache);
  }

  Future<SeerrIssue?> addComment(int issueId, String message) async {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return null;

    _setBusy(issueId, true);
    try {
      final updated = await _api.addIssueComment(issueId: issueId, message: trimmed);
      if (!mounted) return updated;
      _replaceIssue(updated);
      return updated;
    } finally {
      _setBusy(issueId, false);
    }
  }

  Future<SeerrIssue> updateStatus(int issueId, SeerrIssueStatus status) async {
    _setBusy(issueId, true);
    try {
      final updated = await _api.updateIssueStatus(issueId: issueId, status: status);
      if (!mounted) return updated;

      final matchesCurrentFilter = switch (state.filter) {
        SeerrIssueFilter.all => true,
        SeerrIssueFilter.open => updated.isOpen,
        SeerrIssueFilter.resolved => updated.isResolved,
      };

      if (matchesCurrentFilter) {
        _replaceIssue(updated);
      } else {
        final hadIssue = state.issues.any((SeerrIssue i) => i.id == issueId);
        state = state.copyWith(
          issues: state.issues.where((SeerrIssue i) => i.id != issueId).toList(growable: false),
          currentSkip: hadIssue && state.currentSkip > 0 ? state.currentSkip - 1 : state.currentSkip,
          totalResults: hadIssue && state.totalResults > 0 ? state.totalResults - 1 : state.totalResults,
        );
      }

      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
      return updated;
    } finally {
      _setBusy(issueId, false);
    }
  }

  Future<void> deleteIssue(int issueId) async {
    _setBusy(issueId, true);
    try {
      await _api.deleteIssue(issueId);
      if (!mounted) return;
      final hadIssue = state.issues.any((SeerrIssue i) => i.id == issueId);
      state = state.copyWith(
        issues: state.issues.where((SeerrIssue i) => i.id != issueId).toList(growable: false),
        currentSkip: hadIssue && state.currentSkip > 0 ? state.currentSkip - 1 : state.currentSkip,
        totalResults: hadIssue && state.totalResults > 0 ? state.totalResults - 1 : state.totalResults,
      );
      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
    } finally {
      _setBusy(issueId, false);
    }
  }

  void _replaceIssue(SeerrIssue updated) {
    final updatedList = state.issues
        .map((SeerrIssue issue) => issue.id == updated.id ? updated : issue)
        .toList(growable: false);
    state = state.copyWith(issues: updatedList);
  }

  void _setBusy(int issueId, bool busy) {
    if (!mounted) return;
    final next = Set<int>.from(state.busyIssueIds);
    if (busy) {
      next.add(issueId);
    } else {
      next.remove(issueId);
    }
    state = state.copyWith(busyIssueIds: next);
  }
}

class SeerrRequestsDashboardState {
  final SeerrRequestFilterTab filterTab;
  final List<SeerrMediaRequest> requests;
  final Map<String, SeerrDashboardPosterModel> mediaCache;
  final bool isLoading;
  final bool isLoadingMore;
  final Set<int> busyRequestIds;
  final int currentSkip;
  final int totalResults;
  final bool hasMore;
  final String? errorMessage;

  const SeerrRequestsDashboardState({
    this.filterTab = SeerrRequestFilterTab.all,
    this.requests = const [],
    this.mediaCache = const {},
    this.isLoading = false,
    this.isLoadingMore = false,
    this.busyRequestIds = const {},
    this.currentSkip = 0,
    this.totalResults = 0,
    this.hasMore = false,
    this.errorMessage,
  });

  SeerrRequestsDashboardState copyWith({
    SeerrRequestFilterTab? filterTab,
    List<SeerrMediaRequest>? requests,
    Map<String, SeerrDashboardPosterModel>? mediaCache,
    bool? isLoading,
    bool? isLoadingMore,
    Set<int>? busyRequestIds,
    int? currentSkip,
    int? totalResults,
    bool? hasMore,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SeerrRequestsDashboardState(
      filterTab: filterTab ?? this.filterTab,
      requests: requests ?? this.requests,
      mediaCache: mediaCache ?? this.mediaCache,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      busyRequestIds: busyRequestIds ?? this.busyRequestIds,
      currentSkip: currentSkip ?? this.currentSkip,
      totalResults: totalResults ?? this.totalResults,
      hasMore: hasMore ?? this.hasMore,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final seerrRequestsDashboardProvider = StateNotifierProvider.autoDispose
    .family<SeerrRequestsDashboardNotifier, SeerrRequestsDashboardState, SeerrRequestFilterTab>(
  (Ref ref, SeerrRequestFilterTab initialTab) {
    final api = ref.watch(seerrExtendedApiProvider);
    final notifier = SeerrRequestsDashboardNotifier(ref, api, initialTab);
    notifier.load();
    return notifier;
  },
);

class SeerrRequestsDashboardNotifier extends StateNotifier<SeerrRequestsDashboardState> {
  SeerrRequestsDashboardNotifier(
    this.ref,
    this._api,
    SeerrRequestFilterTab initialTab,
  ) : super(SeerrRequestsDashboardState(filterTab: initialTab));

  final Ref ref;
  final SeerrExtendedApi _api;

  static const int _pageSize = 20;

  int _requestToken = 0;

  String? mediaCacheKey(SeerrMedia? media) {
    final tmdbId = media?.tmdbId;
    if (media == null || tmdbId == null) return null;
    final rawType = media.mediaType?.toLowerCase();
    final isTv = rawType == 'tv' || rawType == 'tvshow' || (rawType == null && media.tvdbId != null);
    return '${isTv ? 'tv' : 'movie'}_$tmdbId';
  }

  List<SeerrMediaRequest> _mergeUniqueRequests(
    List<SeerrMediaRequest> existing,
    List<SeerrMediaRequest> incoming,
  ) {
    final seenIds = <int>{for (final item in existing) if (item.id != null) item.id!};
    final merged = <SeerrMediaRequest>[...existing];
    for (final item in incoming) {
      final id = item.id;
      if (id == null || seenIds.add(id)) {
        merged.add(item);
      }
    }
    return merged;
  }

  Future<int?> _resolveCurrentUserId() async {
    final existing = ref.read(seerrUserProvider)?.id;
    if (existing != null) return existing;
    final refreshed = await ref.read(seerrUserProvider.notifier).refreshUser();
    return refreshed?.id;
  }

  Future<void> load() async {
    final token = ++_requestToken;
    final activeTab = state.filterTab;

    if (mounted) {
      state = state.copyWith(isLoading: true, isLoadingMore: false, clearError: true);
    }

    try {
      int? requestedBy;
      if (activeTab == SeerrRequestFilterTab.mine) {
        requestedBy = await _resolveCurrentUserId();
        if (!mounted || token != _requestToken) return;
        if (requestedBy == null) {
          state = state.copyWith(
            isLoading: false,
            errorMessage: 'Unable to determine current Seerr user.',
          );
          return;
        }
      }

      final response = await _api.getRequests(
        take: _pageSize,
        skip: 0,
        filter: activeTab.apiFilter,
        sort: 'added',
        sortDirection: 'desc',
        requestedBy: requestedBy,
      );
      if (!mounted || token != _requestToken) return;

      final rawResults = response.results ?? const <SeerrMediaRequest>[];
      final uniqueResults = _mergeUniqueRequests(const <SeerrMediaRequest>[], rawResults);
      final total = response.pageInfo?.results ?? uniqueResults.length;
      final hasMore = rawResults.isNotEmpty && rawResults.length < total;

      state = state.copyWith(
        requests: uniqueResults,
        currentSkip: rawResults.length,
        totalResults: total,
        hasMore: hasMore,
        isLoading: false,
      );

      await _resolvePostersForRequests(uniqueResults, token);
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final token = _requestToken;
    final activeTab = state.filterTab;
    final requestedSkip = state.currentSkip;

    if (mounted) state = state.copyWith(isLoadingMore: true, clearError: true);

    try {
      int? requestedBy;
      if (activeTab == SeerrRequestFilterTab.mine) {
        requestedBy = await _resolveCurrentUserId();
        if (!mounted || token != _requestToken) return;
        if (requestedBy == null) {
          state = state.copyWith(isLoadingMore: false);
          return;
        }
      }

      final response = await _api.getRequests(
        take: _pageSize,
        skip: requestedSkip,
        filter: activeTab.apiFilter,
        sort: 'added',
        sortDirection: 'desc',
        requestedBy: requestedBy,
      );
      if (!mounted || token != _requestToken) return;

      final newItems = response.results ?? const <SeerrMediaRequest>[];
      final nextSkip = requestedSkip + newItems.length;
      final combined = _mergeUniqueRequests(state.requests, newItems);
      final total = response.pageInfo?.results ?? combined.length;
      final hasMore = newItems.isNotEmpty && nextSkip < total;

      state = state.copyWith(
        requests: combined,
        currentSkip: nextSkip,
        totalResults: total,
        hasMore: hasMore,
        isLoadingMore: false,
      );

      await _resolvePostersForRequests(newItems, token);
    } catch (e) {
      if (!mounted || token != _requestToken) return;
      state = state.copyWith(
        isLoadingMore: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> setFilterTab(SeerrRequestFilterTab tab) async {
    if (state.filterTab == tab) return;
    state = state.copyWith(filterTab: tab);
    await load();
  }

  Future<void> _resolvePostersForRequests(List<SeerrMediaRequest> requests, int token) async {
    final pendingMedia = <String, SeerrMedia>{};
    for (final request in requests) {
      final media = request.media;
      final key = mediaCacheKey(media);
      if (key == null || media == null) continue;
      if (state.mediaCache.containsKey(key) || pendingMedia.containsKey(key)) continue;
      pendingMedia[key] = media;
    }
    if (pendingMedia.isEmpty) return;

    final entries = await Future.wait(
      pendingMedia.entries.map((MapEntry<String, SeerrMedia> entry) async {
        final poster = await _api.resolveMediaPoster(entry.value);
        return MapEntry<String, SeerrDashboardPosterModel?>(entry.key, poster);
      }),
    );

    if (!mounted || token != _requestToken) return;

    final updatedCache = Map<String, SeerrDashboardPosterModel>.from(state.mediaCache);
    for (final entry in entries) {
      if (entry.value != null) {
        updatedCache[entry.key] = entry.value!;
      }
    }
    state = state.copyWith(mediaCache: updatedCache);
  }

  bool _matchesCurrentTab(SeerrMediaRequest updated) {
    final status = updated.requestStatus;
    final mediaStatus = SeerrMediaStatus.fromRaw(updated.media?.status);
    return switch (state.filterTab) {
      SeerrRequestFilterTab.all || SeerrRequestFilterTab.mine => true,
      SeerrRequestFilterTab.pending => status == SeerrRequestStatus.pending,
      SeerrRequestFilterTab.approved => status == SeerrRequestStatus.approved || status == SeerrRequestStatus.completed,
      SeerrRequestFilterTab.available => mediaStatus == SeerrMediaStatus.available,
    };
  }

  Future<void> approveRequest(int requestId) async {
    await _runAction(requestId, () => _api.approveRequest(requestId));
  }

  Future<void> declineRequest(int requestId) async {
    await _runAction(requestId, () => _api.declineRequest(requestId));
  }

  Future<void> retryRequest(int requestId) async {
    await _runAction(requestId, () => _api.retryRequest(requestId));
  }

  Future<void> deleteRequest(int requestId) async {
    _setBusy(requestId, true);
    try {
      await _api.deleteRequest(requestId);
      if (!mounted) return;
      final hadRequest = state.requests.any((SeerrMediaRequest r) => r.id == requestId);
      state = state.copyWith(
        requests: state.requests.where((SeerrMediaRequest r) => r.id != requestId).toList(growable: false),
        currentSkip: hadRequest && state.currentSkip > 0 ? state.currentSkip - 1 : state.currentSkip,
        totalResults: hadRequest && state.totalResults > 0 ? state.totalResults - 1 : state.totalResults,
      );
      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
    } finally {
      _setBusy(requestId, false);
    }
  }

  Future<void> _runAction(
    int requestId,
    Future<SeerrMediaRequest> Function() action,
  ) async {
    _setBusy(requestId, true);
    try {
      final updated = await action();
      if (!mounted) return;

      if (!_matchesCurrentTab(updated)) {
        final hadRequest = state.requests.any((SeerrMediaRequest r) => r.id == requestId);
        state = state.copyWith(
          requests: state.requests.where((SeerrMediaRequest r) => r.id != requestId).toList(growable: false),
          currentSkip: hadRequest && state.currentSkip > 0 ? state.currentSkip - 1 : state.currentSkip,
          totalResults: hadRequest && state.totalResults > 0 ? state.totalResults - 1 : state.totalResults,
        );
      } else {
        final nextRequests = state.requests.map((SeerrMediaRequest existing) {
          if (existing.id != requestId) return existing;
          return SeerrMediaRequest(
            id: updated.id ?? existing.id,
            status: updated.status ?? existing.status,
            media: updated.media ?? existing.media,
            createdAt: updated.createdAt ?? existing.createdAt,
            updatedAt: updated.updatedAt ?? existing.updatedAt,
            requestedBy: updated.requestedBy ?? existing.requestedBy,
            modifiedBy: updated.modifiedBy ?? existing.modifiedBy,
            is4k: updated.is4k ?? existing.is4k,
            seasons: updated.seasons ?? existing.seasons,
            serverId: updated.serverId ?? existing.serverId,
            profileId: updated.profileId ?? existing.profileId,
            rootFolder: updated.rootFolder ?? existing.rootFolder,
          );
        }).toList(growable: false);
        state = state.copyWith(requests: nextRequests);
      }

      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
    } finally {
      _setBusy(requestId, false);
    }
  }

  void _setBusy(int requestId, bool busy) {
    if (!mounted) return;
    final next = Set<int>.from(state.busyRequestIds);
    if (busy) {
      next.add(requestId);
    } else {
      next.remove(requestId);
    }
    state = state.copyWith(busyRequestIds: next);
  }
}
