import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/models/api_result.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_service_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

part 'seerr_request_provider.freezed.dart';
part 'seerr_request_provider.g.dart';

@riverpod
class SeerrRequest extends _$SeerrRequest {
  int _initToken = 0;
  bool _usersAttempted = false;

  SeerrService get api => ref.read(seerrApiProvider);

  @override
  SeerrRequestModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
    ++_initToken;
    _usersAttempted = false;
    return SeerrRequestModel();
  }

  Future<void> initialize(SeerrDashboardPosterModel poster) async {
    final token = ++_initToken;
    _usersAttempted = false;
    state = SeerrRequestModel(poster: poster);

    SeerrUserModel? currentUserBody;
    try {
      currentUserBody = await ref.read(seerrUserProvider.notifier).refreshUser();
    } catch (_) {
      currentUserBody = ref.read(seerrUserProvider);
    }
    if (!ref.mounted || token != _initToken) return;

    // Set currentUser immediately so failures in secondary server/quota fetches
    // never leave currentUser == null and break permission evaluation.
    state = state.copyWith(
      currentUser: currentUserBody,
      selectedUser: currentUserBody,
    );

    final isTv = poster.type == SeerrMediaType.tvshow;
    SeerrDashboardPosterModel updatedPoster = poster;

    try {
      if (isTv) {
        final tvDetailsResponse = await api.tvDetails(tvId: poster.tmdbId);
        if (!ref.mounted || token != _initToken) return;
        if (tvDetailsResponse.isSuccessful && tvDetailsResponse.body != null) {
          final details = tvDetailsResponse.body!;
          final isAnime = SeerrHelpers.isAnime(details);
          final seasonStatusMap = SeerrHelpers.buildSeasonStatusMap(details);

          updatedPoster = poster.copyWith(
            seasons: details.seasons,
            seasonStatuses: seasonStatusMap.isEmpty ? poster.seasonStatuses : seasonStatusMap,
            mediaInfo: details.mediaInfo,
          );
          final userRegion = currentUserBody?.settings?.discoverRegion ?? 'US';
          final contentRating = SeerrHelpers.extractContentRating(details.contentRatings, userRegion);
          state = state.copyWith(
            poster: updatedPoster,
            isAnime: isAnime,
            genres: details.genres ?? const [],
            voteAverage: details.voteAverage,
            contentRating: contentRating,
            releaseDate: details.firstAirDate,
          );
        }
      } else {
        final movieDetailsResponse = await api.movieDetails(tmdbId: poster.tmdbId);
        if (!ref.mounted || token != _initToken) return;
        if (movieDetailsResponse.isSuccessful && movieDetailsResponse.body != null) {
          final details = movieDetailsResponse.body!;
          updatedPoster = poster.copyWith(mediaInfo: details.mediaInfo);
          final userRegion = currentUserBody?.settings?.discoverRegion ?? 'US';
          final contentRating = SeerrHelpers.extractContentRating(details.contentRatings, userRegion);
          state = state.copyWith(
            poster: updatedPoster,
            genres: details.genres ?? const [],
            voteAverage: details.voteAverage,
            contentRating: contentRating,
            releaseDate: details.releaseDate,
          );
        }
      }
    } catch (_) {
      // Keep initial poster data if details refresh fails transiently.
    }

    if (isTv) {
      _initializeSeasonSelection(updatedPoster);
    }

    await _loadQuotaForUser(currentUserBody?.id, force: true, token: token);
    if (!ref.mounted || token != _initToken) return;

    if (currentUserBody?.canManageUsers == true) {
      // Preload available users once so the "Request As" picker is populated on first tap.
      await loadUsers(token: token);
      if (!ref.mounted || token != _initToken) return;
    }

    final canRequestStandard = currentUserBody?.canRequestStandard(isTv: isTv) ?? false;
    final canRequest4k = currentUserBody?.canRequest4k(isTv: isTv) ?? false;

    try {
      if (isTv) {
        final servers = await api.sonarrServers();
        if (!ref.mounted || token != _initToken) return;

        final has4kServer = servers.any((s) => s.is4k == true);
        final hasStandardServer = servers.any((s) => s.is4k != true);
        final initialUse4k = canRequest4k && has4kServer && (!canRequestStandard || !hasStandardServer);

        final nextState = state.copyWith(
          sonarrServers: servers,
          use4k: initialUse4k,
        );
        final selectedServer = nextState.activeSonarr;
        state = nextState.copyWith(
          selectedSonarrServer: selectedServer,
          selectedProfile: nextState.pickProfileForServer(selectedServer),
          selectedRootFolder: nextState.pickRootFolderForServer(selectedServer),
          selectedTags: nextState.pickTagsForServer(selectedServer),
        );
      } else {
        final servers = await api.radarrServers();
        if (!ref.mounted || token != _initToken) return;

        final has4kServer = servers.any((s) => s.is4k == true);
        final hasStandardServer = servers.any((s) => s.is4k != true);
        final initialUse4k = canRequest4k && has4kServer && (!canRequestStandard || !hasStandardServer);

        final nextState = state.copyWith(
          radarrServers: servers,
          use4k: initialUse4k,
        );
        final selectedServer = nextState.activeRadarr;
        state = nextState.copyWith(
          selectedRadarrServer: selectedServer,
          selectedProfile: nextState.pickProfileForServer(selectedServer),
          selectedRootFolder: nextState.pickRootFolderForServer(selectedServer),
          selectedTags: nextState.pickTagsForServer(selectedServer),
        );
      }
    } catch (_) {
      // Server listing failure should not block basic requests when Seerr uses server defaults.
      if (!ref.mounted || token != _initToken) return;
      if (canRequest4k && !canRequestStandard) {
        state = state.copyWith(use4k: true);
      }
    }
  }

  Future<void> loadUsers({int? token}) async {
    if (_usersAttempted && state.availableUsers.isNotEmpty) return;
    _usersAttempted = true;
    final activeToken = token ?? _initToken;
    try {
      final users = await api.users();
      if (!ref.mounted || activeToken != _initToken) return;
      state = state.copyWith(availableUsers: users);
    } catch (_) {
      // Allow manual retry later only if explicitly requested.
    }
  }

  Future<void> _loadQuotaForUser(int? userId, {bool force = false, int? token}) async {
    if (userId == null) return;
    if (!force && state.userQuotas.containsKey(userId)) return;

    final activeToken = token ?? _initToken;
    try {
      final quota = await api.userQuota(userId: userId);
      if (!ref.mounted || activeToken != _initToken) return;
      if (quota != null) {
        state = state.copyWith(userQuotas: {...state.userQuotas, userId: quota});
      } else if (force && state.userQuotas.containsKey(userId)) {
        final updated = Map<int, SeerrUserQuota>.from(state.userQuotas)..remove(userId);
        state = state.copyWith(userQuotas: updated);
      }
    } catch (_) {
      // Ignore transient quota fetch failures.
    }
  }

  void selectProfile(SeerrServiceProfile profile) {
    state = state.copyWith(selectedProfile: profile);
  }

  void selectRootFolder(String folder) {
    state = state.copyWith(selectedRootFolder: folder);
  }

  void selectTags(List<SeerrServiceTag> tags) {
    state = state.copyWith(selectedTags: tags);
  }

  void toggleSeason(int seasonNumber, bool value) {
    if (state.isRequestedAlready(seasonNumber)) return;
    final current = Map<int, bool>.from(state.selectedSeasons);
    current[seasonNumber] = value;
    state = state.copyWith(selectedSeasons: current);
  }

  Future<void> selectUser(SeerrUserModel user) async {
    state = state.copyWith(selectedUser: user);
    await _loadQuotaForUser(user.id, force: true);
  }

  void selectServer(SeerrServer? server) {
    if (server == null) {
      state = state.copyWith(use4k: false, selectedTags: const []);
      return;
    }

    final is4kTarget = server.is4k == true && state.has4k && state.canRequest4k;
    if (server is SeerrSonarrServer) {
      state = state.copyWith(
        selectedSonarrServer: server,
        selectedProfile: state.pickProfileForServer(server),
        selectedRootFolder: state.pickRootFolderForServer(server),
        selectedTags: state.pickTagsForServer(server),
        use4k: is4kTarget,
      );
    } else if (server is SeerrRadarrServer) {
      state = state.copyWith(
        selectedRadarrServer: server,
        selectedProfile: state.pickProfileForServer(server),
        selectedRootFolder: state.pickRootFolderForServer(server),
        selectedTags: state.pickTagsForServer(server),
        use4k: is4kTarget,
      );
    }
  }

  void toggle4k(bool enabled) {
    final poster = state.poster;
    if (poster == null) return;

    final allow4k = enabled && state.has4k && state.canRequest4k;
    final nextState = state.copyWith(use4k: allow4k);

    if (poster.type == SeerrMediaType.tvshow) {
      final selectedServer = nextState.activeSonarr;
      state = nextState.copyWith(
        selectedSonarrServer: selectedServer,
        selectedProfile: nextState.pickProfileForServer(selectedServer),
        selectedRootFolder: nextState.pickRootFolderForServer(selectedServer),
        selectedTags: nextState.pickTagsForServer(selectedServer),
      );
    } else {
      final selectedServer = nextState.activeRadarr;
      state = nextState.copyWith(
        selectedRadarrServer: selectedServer,
        selectedProfile: nextState.pickProfileForServer(selectedServer),
        selectedRootFolder: nextState.pickRootFolderForServer(selectedServer),
        selectedTags: nextState.pickTagsForServer(selectedServer),
      );
    }
  }

  Future<ApiResult<SeerrMediaRequest?>?> submitRequest({List<int>? seasonsOverride}) async {
    final poster = state.poster;
    if (poster == null) return null;

    final canOverrideUser = state.currentUser?.canManageUsers ?? false;
    final userId = canOverrideUser ? (state.selectedUser?.id ?? state.currentUser?.id) : null;
    final canSendAdvanced = state.currentUser?.canRequestAdvanced ?? false;

    final isTv = poster.type == SeerrMediaType.tvshow;
    final selectedServer = isTv ? state.selectedSonarrServer : state.selectedRadarrServer;
    final effectiveIs4k = selectedServer?.is4k ?? state.use4k;

    final serverId = canSendAdvanced ? selectedServer?.id : null;
    final profileId = canSendAdvanced ? state.selectedProfile?.id : null;
    final rootFolder = canSendAdvanced ? (state.selectedRootFolder ?? state.defaultRootFolder) : null;
    final tags = canSendAdvanced ? state.selectedTags.map((t) => t.id).whereType<int>().toList() : null;

    try {
      if (isTv) {
        final response = await api.requestSeries(
          tmdbId: poster.tmdbId,
          is4k: effectiveIs4k,
          userId: userId,
          serverId: serverId,
          profileId: profileId,
          rootFolder: rootFolder,
          tags: tags,
          seasons: seasonsOverride ?? state.selectedSeasonNumbers,
        );
        return response.apiResult;
      } else {
        final response = await api.requestMovie(
          tmdbId: poster.tmdbId,
          is4k: effectiveIs4k,
          userId: userId,
          serverId: serverId,
          profileId: profileId,
          rootFolder: rootFolder,
          tags: tags,
        );
        return response.apiResult;
      }
    } catch (e) {
      return ApiResult.failure(ApiError(message: e.toString()));
    }
  }

  Future<void> deleteRequest() async {
    final poster = state.poster;
    final requestId = state.activeRequestId;
    if (poster == null || requestId == null) return;

    await api.deleteRequest(requestId: requestId);
  }

  void _initializeSeasonSelection(SeerrDashboardPosterModel poster) {
    final seasons = poster.seasons ?? const <SeerrSeason>[];
    final statuses = poster.seasonStatuses ?? const <int, SeerrMediaStatus>{};

    final selection = <int, bool>{};
    for (final season in seasons) {
      final number = season.seasonNumber;
      if (number == null) continue;
      final status = statuses[number];
      final locked = status != null && status.isKnown && status != SeerrMediaStatus.deleted;
      selection[number] = locked;
    }

    state = state.copyWith(
      selectedSeasons: selection,
      seasonStatuses: statuses,
    );
  }

  void selectAllSeasons() {
    final hasRegularSeasons = state.selectedSeasons.keys.any((n) => n > 0 && !state.isRequestedAlready(n));
    final updatedSelection = <int, bool>{};
    for (final seasonNumber in state.selectedSeasons.keys) {
      if (state.isRequestedAlready(seasonNumber)) {
        updatedSelection[seasonNumber] = true;
      } else if (seasonNumber == 0 && hasRegularSeasons) {
        updatedSelection[seasonNumber] = state.selectedSeasons[seasonNumber] ?? false;
      } else {
        updatedSelection[seasonNumber] = true;
      }
    }
    state = state.copyWith(selectedSeasons: updatedSelection);
  }
}

@Freezed(copyWith: true)
abstract class SeerrRequestModel with _$SeerrRequestModel {
  const SeerrRequestModel._();

  factory SeerrRequestModel({
    SeerrDashboardPosterModel? poster,
    @Default([]) List<SeerrSonarrServer> sonarrServers,
    @Default([]) List<SeerrRadarrServer> radarrServers,
    SeerrSonarrServer? selectedSonarrServer,
    SeerrRadarrServer? selectedRadarrServer,
    SeerrServiceProfile? selectedProfile,
    String? selectedRootFolder,
    @Default([]) List<SeerrServiceTag> selectedTags,
    @Default({}) Map<int, bool> selectedSeasons,
    @Default({}) Map<int, SeerrMediaStatus> seasonStatuses,
    @Default({}) Map<int, SeerrUserQuota> userQuotas,
    SeerrUserModel? currentUser,
    SeerrUserModel? selectedUser,
    @Default([]) List<SeerrUserModel> availableUsers,
    @Default(false) bool use4k,
    @Default(false) bool isAnime,
    @Default([]) List<SeerrGenre> genres,
    double? voteAverage,
    String? contentRating,
    String? releaseDate,
  }) = _SeerrRequestModel;

  bool get isTv => poster?.type == SeerrMediaType.tvshow;

  SeerrUserModel? get requestingUser => selectedUser ?? currentUser;

  List<SeerrMediaRequest> get _activeRequests => (poster?.mediaInfo?.requests ?? const <SeerrMediaRequest>[]).where(
        (request) {
          if (request.id == null) return false;
          final status = SeerrRequestStatus.fromRaw(request.status);
          return status == SeerrRequestStatus.pending || status == SeerrRequestStatus.approved;
        },
      ).toList(growable: false);

  bool get hasExistingRequest => _activeRequests.isNotEmpty;

  int? get activeRequestId {
    final requests = _activeRequests;
    if (requests.isEmpty) return null;

    final preferred = requests.firstWhereOrNull((request) => (request.is4k ?? false) == use4k);
    return preferred?.id ?? requests.first.id;
  }

  bool get canDeleteRequest {
    final id = activeRequestId;
    if (id == null) return false;
    if (currentUser?.canManageRequests == true) return true;
    final active = _activeRequests.firstWhereOrNull((r) => r.id == id);
    if (active == null) return false;
    return active.requestStatus == SeerrRequestStatus.pending &&
        currentUser?.id != null &&
        active.requestedBy?.id == currentUser?.id;
  }

  bool get canRequestStandard => currentUser?.canRequestStandard(isTv: isTv) ?? false;

  bool get canRequest4k => currentUser?.canRequest4k(isTv: isTv) ?? false;

  bool? get hasRequestPermission {
    final user = currentUser;
    if (user == null) return null;
    return user.canRequestMedia(isTv: isTv);
  }

  SeerrQuotaEntry? get activeQuota {
    final userId = requestingUser?.id;
    if (userId == null) return null;
    final quota = userQuotas[userId];
    return isTv ? quota?.tv : quota?.movie;
  }

  bool get isQuotaRestricted {
    final quota = activeQuota;
    if (quota == null) return false;
    if (quota.restricted == true) return true;
    final limit = quota.limit;
    final remaining = quota.remaining;

    if (limit == null || limit <= 0) return false;
    if (remaining != null && remaining <= 0) return true;
    return false;
  }

  SeerrSonarrServer? get fourKSonarr =>
      sonarrServers.firstWhereOrNull((s) => s.is4k == true && s.isDefault == true) ??
      sonarrServers.firstWhereOrNull((s) => s.is4k == true);

  SeerrRadarrServer? get fourKRadarr =>
      radarrServers.firstWhereOrNull((s) => s.is4k == true && s.isDefault == true) ??
      radarrServers.firstWhereOrNull((s) => s.is4k == true);

  SeerrSonarrServer? get defaultSonarr =>
      sonarrServers.firstWhereOrNull((s) => s.is4k != true && s.isDefault == true) ??
      sonarrServers.firstWhereOrNull((s) => s.is4k != true);

  SeerrRadarrServer? get defaultRadarr =>
      radarrServers.firstWhereOrNull((s) => s.is4k != true && s.isDefault == true) ??
      radarrServers.firstWhereOrNull((s) => s.is4k != true);

  SeerrSonarrServer? get activeSonarr {
    if (use4k && canRequest4k) return fourKSonarr ?? defaultSonarr;
    return defaultSonarr ?? (canRequest4k ? fourKSonarr : null);
  }

  SeerrRadarrServer? get activeRadarr {
    if (use4k && canRequest4k) return fourKRadarr ?? defaultRadarr;
    return defaultRadarr ?? (canRequest4k ? fourKRadarr : null);
  }

  bool get has4k => isTv ? fourKSonarr != null : fourKRadarr != null;

  List<SeerrServer> get availableServers {
    final all = isTv ? sonarrServers : radarrServers;
    if (canRequest4k) return all;
    return all.where((s) => s.is4k != true).toList(growable: false);
  }

  SeerrServer? get activeServer => isTv ? selectedSonarrServer : selectedRadarrServer;

  List<SeerrServiceProfile> get availableProfiles =>
      isTv ? (selectedSonarrServer?.profiles ?? const []) : (selectedRadarrServer?.profiles ?? const []);

  List<SeerrServiceTag> get availableTags =>
      isTv ? (selectedSonarrServer?.tags ?? const []) : (selectedRadarrServer?.tags ?? const []);

  List<int>? get selectedSeasonNumbers {
    final enabled =
        selectedSeasons.entries.where((e) => e.value && !isRequestedAlready(e.key)).map((e) => e.key).toList();
    if (enabled.isEmpty) return null;
    return enabled;
  }

  bool isRequestedAlready(int seasonNumber) {
    final status = seasonStatuses[seasonNumber];
    return status != null && status.isKnown && status != SeerrMediaStatus.deleted;
  }

  bool get canSubmitRequest {
    if (hasRequestPermission != true) return false;
    if (isQuotaRestricted) return false;

    final targetIs4k = activeServer?.is4k ?? use4k;
    if (targetIs4k && !canRequest4k) return false;
    if (!targetIs4k && !canRequestStandard) return false;

    if (isTv) {
      return selectedSeasonNumbers?.isNotEmpty ?? false;
    }

    final requests = poster?.mediaInfo?.requests ?? const <SeerrMediaRequest>[];
    if (requests.isEmpty) return true;

    final targetUserId = requestingUser?.id;
    final hasMatchingActiveRequest = requests.any((SeerrMediaRequest request) {
      final status = SeerrRequestStatus.fromRaw(request.status);
      if (status == SeerrRequestStatus.declined || status == SeerrRequestStatus.failed) {
        return false;
      }
      if ((request.is4k ?? false) != targetIs4k) return false;
      if (targetUserId == null) return true;
      return request.requestedBy?.id == targetUserId;
    });
    return !hasMatchingActiveRequest;
  }

  List<SeerrRootFolder> get availableRootFoldersRaw =>
      isTv ? (selectedSonarrServer?.rootFolders ?? const []) : (selectedRadarrServer?.rootFolders ?? const []);

  List<String> get availableRootFolders => availableRootFoldersRaw.map((r) => r.path).whereType<String>().toList();

  String? get defaultRootFolder {
    final server = activeServer;
    if (server is SeerrSonarrServer && isAnime) {
      return server.activeAnimeDirectory ?? server.activeDirectory;
    }
    return server?.activeDirectory;
  }

  String serverLabel(SeerrServer? server) {
    if (server == null) return 'Select Server';
    final name = server.name;
    final is4k = server.is4k;
    final suffix = is4k == true ? ' (4K)' : '';
    return '${name ?? 'Server'}$suffix';
  }

  SeerrServiceProfile? pickProfileForServer(SeerrServer? server) {
    final profiles = server?.profiles;
    final activeId = server is SeerrSonarrServer && isAnime
        ? (server.activeAnimeProfileId ?? server.activeProfileId)
        : server?.activeProfileId;

    if (profiles == null || profiles.isEmpty) return null;
    if (activeId == null) return profiles.first;
    return profiles.firstWhereOrNull((p) => p.id == activeId) ?? profiles.first;
  }

  String? pickRootFolderForServer(SeerrServer? server) {
    final folders = server?.rootFolders;
    final activeDirectory = server is SeerrSonarrServer && isAnime
        ? (server.activeAnimeDirectory ?? server.activeDirectory)
        : server?.activeDirectory;

    final available = folders ?? const [];
    if (available.isEmpty) return activeDirectory;

    final match = available.firstWhereOrNull((r) => r.path == activeDirectory);
    return match?.path ?? activeDirectory ?? available.first.path;
  }

  List<SeerrServiceTag> pickTagsForServer(SeerrServer? server) {
    final activeTagIds = server?.activeTags;
    final serverTags = server?.tags;
    if (activeTagIds == null || activeTagIds.isEmpty || serverTags == null || serverTags.isEmpty) {
      return const [];
    }
    final idSet = activeTagIds.toSet();
    return serverTags.where((tag) => tag.id != null && idSet.contains(tag.id)).toList(growable: false);
  }
}
