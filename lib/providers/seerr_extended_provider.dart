import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_extended_api.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

final seerrExtendedApiProvider = Provider<SeerrExtendedApi>((Ref ref) {
  ref.watch(userProvider.select((u) => u?.seerrCredentials));
  final api = SeerrExtendedApi(
    readCredentials: () => ref.read(userProvider)?.seerrCredentials,
  );
  ref.onDispose(api.dispose);
  return api;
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
    SeerrRequestCount? requestCount,
    List<SeerrDashboardPosterModel>? watchlist,
    bool? isLoading,
  }) {
    return SeerrDashboardSummaryState(
      issueCount: issueCount ?? this.issueCount,
      requestCount: requestCount ?? this.requestCount,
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

  Future<void> refresh({bool includeWatchlist = false}) async {
    final creds = ref.read(userProvider)?.seerrCredentials;
    if (!SeerrHelpers.isConfigured(creds)) {
      if (mounted) state = const SeerrDashboardSummaryState();
      return;
    }

    if (mounted) state = state.copyWith(isLoading: true);

    final user = ref.read(seerrUserProvider);
    final canViewIssues = user == null ||
        user.hasPermission(SeerrPermission.viewIssues) ||
        user.hasPermission(SeerrPermission.manageIssues) ||
        user.hasPermission(SeerrPermission.createIssues);

    SeerrIssueCount? issueCount = state.issueCount;
    SeerrRequestCount? requestCount = state.requestCount;
    List<SeerrDashboardPosterModel> watchlist = state.watchlist;

    final futures = <Future<void>>[
      if (canViewIssues)
        _api.getIssueCount().then((SeerrIssueCount count) {
          issueCount = count;
        }).catchError((Object _) {}),
      _api.getRequestCount().then((SeerrRequestCount count) {
        requestCount = count;
      }).catchError((Object _) {}),
      if (includeWatchlist)
        _api.getWatchlist().then((List<SeerrDashboardPosterModel> items) {
          watchlist = items;
        }).catchError((Object _) {}),
    ];

    await Future.wait(futures);
    if (!mounted) return;

    state = state.copyWith(
      issueCount: issueCount,
      requestCount: requestCount,
      watchlist: watchlist,
      isLoading: false,
    );
  }

  void clear() {
    state = const SeerrDashboardSummaryState();
  }
}

class SeerrIssuesScope {
  final int? mediaId;
  final int? tmdbId;

  const SeerrIssuesScope({
    this.mediaId,
    this.tmdbId,
  });

  bool get hasMediaFilter => mediaId != null || tmdbId != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeerrIssuesScope &&
          runtimeType == other.runtimeType &&
          mediaId == other.mediaId &&
          tmdbId == other.tmdbId;

  @override
  int get hashCode => Object.hash(mediaId, tmdbId);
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

  int get _pageSize => (scope.hasMediaFilter && !state.showAllMedia) ? _filteredPageSize : _defaultPageSize;

  List<SeerrIssue> filteredIssues() {
    if (!scope.hasMediaFilter || state.showAllMedia) return state.issues;
    return state.issues.where((SeerrIssue issue) {
      if (scope.mediaId != null && issue.media?.id == scope.mediaId) return true;
      if (scope.tmdbId != null && issue.media?.tmdbId == scope.tmdbId) return true;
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

  Future<void> load() async {
    if (mounted) {
      state = state.copyWith(isLoading: true, clearError: true);
    }

    try {
      final response = await _api.getIssues(
        take: _pageSize,
        skip: 0,
        filter: state.filter.value,
      );
      if (!mounted) return;

      final total = response.pageInfo?.results ?? response.results.length;
      final fetchedCount = response.results.length;
      final hasMore = fetchedCount > 0 && fetchedCount < total;

      state = state.copyWith(
        issues: response.results,
        currentSkip: fetchedCount,
        totalResults: total,
        hasMore: hasMore,
        isLoading: false,
      );

      await _resolvePostersForIssues(response.results);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    if (mounted) state = state.copyWith(isLoadingMore: true, clearError: true);

    try {
      final response = await _api.getIssues(
        take: _pageSize,
        skip: state.currentSkip,
        filter: state.filter.value,
      );
      if (!mounted) return;

      final combined = <SeerrIssue>[...state.issues, ...response.results];
      final total = response.pageInfo?.results ?? combined.length;
      final hasMore = response.results.isNotEmpty && combined.length < total;

      state = state.copyWith(
        issues: combined,
        currentSkip: combined.length,
        totalResults: total,
        hasMore: hasMore,
        isLoadingMore: false,
      );

      await _resolvePostersForIssues(response.results);
    } catch (e) {
      if (!mounted) return;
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

  Future<void> _resolvePostersForIssues(List<SeerrIssue> issues) async {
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

    if (!mounted) return;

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
        state = state.copyWith(
          issues: state.issues.where((SeerrIssue i) => i.id != issueId).toList(growable: false),
          totalResults: state.totalResults > 0 ? state.totalResults - 1 : 0,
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
      state = state.copyWith(
        issues: state.issues.where((SeerrIssue i) => i.id != issueId).toList(growable: false),
        totalResults: state.totalResults > 0 ? state.totalResults - 1 : 0,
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
