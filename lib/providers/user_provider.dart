import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/enum_models.dart';
import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart' as enums;
import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/api_result.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/library_filters_model.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/models/settings/home_settings_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/image_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/services/local_pin_hasher.dart';
import 'package:fladder/util/map_bool_helper.dart';

part 'user_provider.g.dart';

@riverpod
bool showSyncButtonProvider(Ref ref) {
  final userCanSync = ref.watch(userProvider.select((value) => value?.canDownload ?? false));
  final hasSyncedItems = ref.watch(syncProvider.select((value) => value.items.isNotEmpty));
  return userCanSync || hasSyncedItems;
}

@Riverpod(keepAlive: true)
class User extends _$User {
  late final JellyService api = ref.read(jellyApiProvider);

  set userState(AccountModel? account) {
    final previous = state;
    if (account == null) {
      _cancelPendingConfigUpdate();
      state = null;
      return;
    }
    if (previous != null && !previous.sameIdentity(account)) {
      _cancelPendingConfigUpdate();
    }
    final updated = account.copyWith(
      lastUsed: DateTime.now(),
      localPin: LocalPinHasher.ensureHashed(account.localPin),
    );
    state = updated;
    unawaited(ref.read(sharedUtilityProvider).updateAccountInfo(updated));
  }

  bool _isSameActiveUser(AccountModel? expected) {
    if (!ref.mounted || expected == null) return false;
    final current = state;
    return current != null && current.sameIdentity(expected);
  }

  Future<Response<bool>> quickConnect(String pin) async => api.quickConnect(pin);

  Future<Response<AccountModel>?> updateInformation() async {
    final startingUser = state;
    if (startingUser == null) return null;
    try {
      var response = await api.usersMeGet();
      if (!_isSameActiveUser(startingUser)) return null;
      var quickConnectStatus = await api.quickConnectEnabled();
      if (!_isSameActiveUser(startingUser)) return null;
      var systemConfiguration = await api.systemConfigurationGet();
      if (!_isSameActiveUser(startingUser)) return null;

      final customConfig = await api.getCustomConfig();
      if (!_isSameActiveUser(startingUser)) return null;

      var imageUrl = ref.read(imageUtilityProvider).getUserImageUrl(response.body?.id ?? "");

      final user = response.body;
      if (user == null) return null;

      if (response.isSuccessful && response.body != null && _isSameActiveUser(startingUser)) {
        userState = state?.copyWith(
          name: user.name ?? state?.name ?? "",
          policy: user.policy,
          avatar: imageUrl,
          serverConfiguration: systemConfiguration.body,
          userConfiguration: user.configuration,
          quickConnectState: quickConnectStatus.body ?? false,
          latestItemsExcludes: user.configuration?.latestItemsExcludes ?? [],
          userSettings: customConfig.body,
          libraryFilters: customConfig.body?.libraryFilters ?? state?.libraryFilters ?? [],
          hasConfiguredPassword: user.hasConfiguredPassword ?? false,
          hasPassword: user.hasPassword ?? false,
        );
        return response.copyWith(body: state);
      }
    } catch (e) {
      return null;
    }
    return null;
  }

  void setRememberAudioSelections() async {
    final startingUser = state;
    if (startingUser == null) return;
    final newUserConfiguration = await api.updateRememberAudioSelections();
    if (newUserConfiguration != null && _isSameActiveUser(startingUser)) {
      userState = state?.copyWith(userConfiguration: newUserConfiguration);
    }
  }

  void setRememberSubtitleSelections() async {
    final startingUser = state;
    if (startingUser == null) return;
    final newUserConfiguration = await api.updateRememberSubtitleSelections();
    if (newUserConfiguration != null && _isSameActiveUser(startingUser)) {
      userState = state?.copyWith(userConfiguration: newUserConfiguration);
    }
  }

  void updateSubtitleLanguagePreference(String? language) async {
    final startingUser = state;
    final currentUserConfiguration = startingUser?.userConfiguration;
    if (startingUser == null || currentUserConfiguration == null) return;

    final normalizedLanguage = language?.trim().toLowerCase();
    final updated = currentUserConfiguration.copyWithWrapped(
      subtitleLanguagePreference:
          Wrapped<String?>.value((normalizedLanguage?.isEmpty ?? true) ? null : normalizedLanguage),
    );
    final newUserConfiguration = await api.updateUserConfiguration(updated);
    if (newUserConfiguration != null && _isSameActiveUser(startingUser)) {
      userState = state?.copyWith(userConfiguration: newUserConfiguration);
    }
  }

  void updateSubtitleMode(enums.SubtitlePlaybackMode? mode) async {
    final startingUser = state;
    final currentUserConfiguration = startingUser?.userConfiguration;
    if (startingUser == null || currentUserConfiguration == null) return;

    final updated = currentUserConfiguration.copyWith(subtitleMode: mode);
    final newUserConfiguration = await api.updateUserConfiguration(updated);
    if (newUserConfiguration != null && _isSameActiveUser(startingUser)) {
      userState = state?.copyWith(userConfiguration: newUserConfiguration);
    }
  }

  void setBackwardSpeed(int value) {
    final userSettings = state?.userSettings?.copyWith(skipBackDuration: Duration(seconds: value));
    if (userSettings != null) {
      updateCustomConfig(userSettings);
    }
  }

  void setForwardSpeed(int value) {
    final userSettings = state?.userSettings?.copyWith(skipForwardDuration: Duration(seconds: value));
    if (userSettings != null) {
      updateCustomConfig(userSettings);
    }
  }

  Completer<Response<dynamic>?>? _configCompleter;
  Timer? _configTimer;

  void _cancelPendingConfigUpdate() {
    _configTimer?.cancel();
    _configTimer = null;
    final pending = _configCompleter;
    _configCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(null);
    }
  }

  Future<Response<dynamic>?> updateCustomConfig(UserSettings settings) async {
    final startingUser = state;
    if (startingUser == null) {
      return null;
    }
    state = startingUser.copyWith(userSettings: settings);

    _configCompleter ??= Completer<Response<dynamic>?>();
    final completer = _configCompleter!;
    _configTimer?.cancel();
    _configTimer = Timer(const Duration(seconds: 1), () async {
      _configTimer = null;
      if (!_isSameActiveUser(startingUser)) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
        if (identical(_configCompleter, completer)) {
          _configCompleter = null;
        }
        return;
      }
      try {
        final response = await api.setCustomConfig(settings);
        if (!completer.isCompleted) {
          completer.complete(response);
        }
      } catch (_) {
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      } finally {
        if (identical(_configCompleter, completer)) {
          _configCompleter = null;
        }
      }
    });

    return completer.future;
  }

  Future<ApiResult> refreshMetaData(
    String itemId, {
    MetadataRefresh? metadataRefreshMode,
    bool? replaceAllMetadata,
    bool? replaceTrickplayImages,
  }) async {
    return api
        .itemsItemIdRefreshPost(
          itemId: itemId,
          metadataRefreshMode: switch (metadataRefreshMode) {
            MetadataRefresh.defaultRefresh => MetadataRefresh.defaultRefresh,
            _ => MetadataRefresh.fullRefresh,
          },
          imageRefreshMode: switch (metadataRefreshMode) {
            MetadataRefresh.defaultRefresh => MetadataRefresh.defaultRefresh,
            _ => MetadataRefresh.fullRefresh,
          },
          replaceAllMetadata: switch (metadataRefreshMode) {
            MetadataRefresh.fullRefresh => true,
            _ => false,
          },
          replaceAllImages: switch (metadataRefreshMode) {
            MetadataRefresh.fullRefresh => replaceAllMetadata,
            MetadataRefresh.validation => replaceAllMetadata,
            _ => false,
          },
          replaceTrickplayImages: switch (metadataRefreshMode) {
            MetadataRefresh.fullRefresh => replaceTrickplayImages,
            MetadataRefresh.validation => replaceTrickplayImages,
            _ => false,
          },
        )
        .apiResult;
  }

  Future<Response<UserData>?> setAsFavorite(bool favorite, String itemId) async {
    final response = await (favorite
        ? api.usersUserIdFavoriteItemsItemIdPost(itemId: itemId)
        : api.usersUserIdFavoriteItemsItemIdDelete(itemId: itemId));
    return Response(response.base, UserData.fromDto(response.body));
  }

  Future<Response<UserData>?> markAsPlayed(bool enable, String itemId) async {
    final response = await (enable
        ? api.usersUserIdPlayedItemsItemIdPost(
            itemId: itemId,
            datePlayed: DateTime.now(),
          )
        : api.usersUserIdPlayedItemsItemIdDelete(
            itemId: itemId,
          ));
    return Response(response.base, UserData.fromDto(response.body));
  }

  void clear() => userState = null;
  void updateUser(AccountModel? user) => userState = user;
  void loginUser(AccountModel? user) {
    final previous = state;
    if (user == null || (previous != null && !previous.sameIdentity(user))) {
      _cancelPendingConfigUpdate();
    }
    state = user;
  }
  void setAuthMethod(Authentication method) => userState = state?.copyWith(authMethod: method);
  Future<bool> setServerURL(String value) async {
    final user = state;
    if (user == null) return false;
    final url = normalizeUrl(value);
    if (url.isEmpty) return false;
    final serverInfo = await fetchSystemInfoDynamic(url);
    if (!_isSameActiveUser(user)) return false;
    if (serverInfo?.id != user.credentials.serverId) return false;
    final current = state!;
    userState = current.copyWith(credentials: current.credentials.copyWith(url: url));
    return true;
  }

  void setLocalURL(String? value) {
    final user = state;
    if (user == null) return;
    final trimmed = value?.trim();
    final String? normalized;
    if (trimmed == null || trimmed.isEmpty) {
      normalized = null;
    } else {
      final candidate = normalizeUrl(trimmed);
      if (candidate.isEmpty) return;
      normalized = candidate;
    }
    userState = user.copyWith(
      credentials: user.credentials.copyWith(localUrl: normalized),
    );
  }

  void setSeerrServerUrl(String? value) {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      serverUrl: value?.trim() ?? "",
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void logoutSeerr() {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      apiKey: "",
      sessionCookie: "",
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void setSeerrApiKey(String? value) {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      apiKey: value?.trim() ?? "",
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void setSeerrSessionCookie(String? value) {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      sessionCookie: value?.trim() ?? "",
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void setSeerrCustomHeaders(Map<String, String> headers) {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      customHeaders: headers,
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void clearSeerrCustomHeaders() {
    final user = state;
    if (user == null) return;
    final updated = (user.seerrCredentials ?? const SeerrCredentialsModel()).copyWith(
      customHeaders: {},
    );
    userState = user.copyWith(seerrCredentials: updated);
  }

  void addSearchQuery(String value) {
    if (value.isEmpty) return;
    final newList = state?.searchQueryHistory.toList() ?? [];
    if (newList.contains(value)) {
      newList.remove(value);
    }
    newList.add(value);
    userState = state?.copyWith(searchQueryHistory: newList);
  }

  void removeSearchQuery(String value) {
    final updated = [...?state?.searchQueryHistory]..remove(value);
    userState = state?.copyWith(
      searchQueryHistory: updated.take(50).toList(),
    );
  }

  void clearSearchQuery() {
    userState = state?.copyWith(searchQueryHistory: []);
  }

  Future<void> logoutUser() async {
    _cancelPendingConfigUpdate();
    await ref.read(videoPlayerProvider).stop();
    if (state == null) return;
    userState = null;
  }

  Future<void> forceLogoutUser(AccountModel account) async {
    final rawUrl = account.credentials.url.isNotEmpty
        ? account.credentials.url
        : (account.credentials.localUrl ?? '');
    final baseUrl = normalizeUrl(rawUrl);
    if (baseUrl.isNotEmpty && account.credentials.token.isNotEmpty) {
      final scopedApi = createJellyfinApiForAccount(
        ref,
        baseUrl,
        account.credentials.header(ref),
      );
      try {
        await scopedApi.sessionsLogoutPost().timeout(const Duration(seconds: 5));
      } catch (_) {
        // Best-effort token revocation on server; local removal still proceeds.
      } finally {
        scopedApi.client.dispose();
      }
    }
    if (ref.mounted && state != null && state!.sameIdentity(account)) {
      userState = null;
    }
  }

  @override
  AccountModel? build() {
    ref.onDispose(_cancelPendingConfigUpdate);
    return null;
  }

  void removeFilter(LibraryFiltersModel model) {
    final currentList = (state?.userSettings?.libraryFilters ?? []).toList(growable: true);
    currentList.remove(model);

    final userSettings = state?.userSettings?.copyWith(libraryFilters: currentList);
    if (userSettings != null) {
      updateCustomConfig(userSettings);
    }
  }

  void saveFilter(LibraryFiltersModel model) {
    final currentList = (state?.userSettings?.libraryFilters ?? []).toList(growable: true);
    final index = currentList.indexWhere((value) => value.id == model.id);
    if (index != -1) {
      currentList[index] = model;
    } else {
      currentList.add(model);
    }
    final userSettings = state?.userSettings?.copyWith(libraryFilters: currentList);
    if (userSettings != null) {
      updateCustomConfig(userSettings);
    }
  }

  void hideFilterFromSideBar(LibraryFiltersModel model) {
    final currentList = (state?.userSettings?.libraryFilters ?? []).toList(growable: true);
    final index = currentList.indexWhere((value) => value.id == model.id);
    if (index != -1) {
      final updatedModel =
          model.copyWith(sortKeys: model.sortKeys.setKey(FilterSortKey.sideBar, false, addIfNotExists: true));
      currentList[index] = updatedModel;
      final userSettings = state?.userSettings?.copyWith(libraryFilters: currentList);
      if (userSettings != null) {
        updateCustomConfig(userSettings);
      }
    }
  }

  void deleteAllFilters() =>
      userState = state?.copyWith(userSettings: state?.userSettings?.copyWith(libraryFilters: []));

  String? createDownloadUrl(ItemBaseModel item) {
    final token = state?.credentials.token;
    if (token == null || token.isEmpty) return null;
    final url = buildServerUrl(
      ref,
      pathSegments: ['Items', item.id, 'Download'],
      queryParameters: {'ApiKey': token},
    );
    return url.isEmpty ? null : url;
  }

  Future<void> createNewUser(
    String userName,
    String password, {
    required bool enableAllFolders,
    required List<String> enabledFolders,
  }) async {
    final newUser = (await api.createNewUser(
      CreateUserByName(name: userName, password: password),
    ))
        .body;
    if (newUser == null) return;
    await api.setUserPolicy(
      id: newUser.id ?? "",
      policy: newUser.policy?.copyWith(
        enableAllFolders: enableAllFolders,
        enabledFolders: enabledFolders,
      ),
    );
  }

  void toggleIncognitoMode() {
    final currentMode = state?.incognitoMode;
    userState = state?.copyWith(incognitoMode: currentMode == true ? null : true);
  }

  void updateFilterSortOrder(FilterSortKey key, List<String> newOrder) {
    final currentSortOrder = state?.userSettings?.filterSortOrder ?? {};
    final updatedSortOrder = Map<FilterSortKey, List<String>>.from(currentSortOrder);
    updatedSortOrder[key] = newOrder;

    final userSettings = state?.userSettings?.copyWith(filterSortOrder: updatedSortOrder);
    if (userSettings != null) {
      updateCustomConfig(userSettings);
    }
  }

  void setDashboardSorting(List<DashboardSorting> items) {
    final currentSorting = state?.userSettings?.dashboardSorting ?? {};

    final updatedSorting = <DashboardSorting, bool>{
      for (final item in items) item: currentSorting[item] ?? true,
    };

    final newUserSettings = state?.userSettings?.copyWith(pDashboardSorting: updatedSorting);

    if (newUserSettings != null) {
      state = state?.copyWith(userSettings: newUserSettings);
      updateCustomConfig(newUserSettings);
    }
  }

  void setDashboardEnabled(List<DashboardSorting> enabledItems) {
    final currentSorting = state?.userSettings?.dashboardSorting ?? {};

    final updatedSorting = <DashboardSorting, bool>{
      for (final key in currentSorting.keys) key: enabledItems.contains(key),
    };

    final newUserSettings = state?.userSettings?.copyWith(pDashboardSorting: updatedSorting);

    if (newUserSettings != null) {
      state = state?.copyWith(userSettings: newUserSettings);
      updateCustomConfig(newUserSettings);
    }
  }
}
