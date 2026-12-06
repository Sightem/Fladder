import 'package:material_ui/material_ui.dart';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/api_result.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/login_screen_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/dashboard_provider.dart';
import 'package:fladder/providers/favourites_provider.dart';
import 'package:fladder/providers/image_provider.dart';
import 'package:fladder/providers/library_screen_provider.dart';
import 'package:fladder/providers/live_tv_provider.dart';
import 'package:fladder/providers/music_dashboard_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_dashboard_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_search_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/screens/login/lock_screen.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/services/local_network_permission.dart';
import 'package:fladder/util/fladder_config.dart';
import 'package:fladder/util/list_extensions.dart';
import 'package:fladder/util/localization_helper.dart';

final authProvider = StateNotifierProvider<AuthNotifier, LoginScreenModel>((ref) {
  return AuthNotifier(ref);
});

class AuthNotifier extends StateNotifier<LoginScreenModel> {
  AuthNotifier(this.ref) : super(LoginScreenModel());

  final Ref ref;

  late final JellyService api = ref.read(jellyApiProvider);
  int _serverFetchGeneration = 0;

  BuildContext? get localContext => ref.read(localizationContextProvider);

  Future<void> initModel() async {
    ref.read(userProvider.notifier).clear();
    final currentAccounts = getSavedAccounts();
    ref.read(lockScreenActiveProvider.notifier).update((state) => true);
    if (FladderConfig.baseUrl != null) {
      final url = FladderConfig.baseUrl;
      state = state.copyWith(
        hasBaseUrl: true,
      );
      if (url != null) {
        await setServer(url);
      }
    }
    state = state.copyWith(
      accounts: currentAccounts,
      screen: currentAccounts.isEmpty ? LoginScreenType.login : LoginScreenType.users,
    );
    final message = localContext?.localized.unreadableAccountsLogInAgain;
    if (message != null && ref.read(sharedUtilityProvider).hasUnreadableAccounts) {
      FladderSnack.show(message, duration: const Duration(seconds: 8));
    }
  }

  Future<void> _fetchServerInfo(String url) async {
    final generation = ++_serverFetchGeneration;
    try {
      final newCredentials = CredentialsModel.createNewCredentials().copyWith(url: url);
      final newLoginModel = ServerLoginModel(tempCredentials: newCredentials);
      state = state.copyWith(
        serverLoginModel: newLoginModel,
        loading: true,
      );
      final publicUsers = (await getPublicUsers())?.body ?? [];
      if (generation != _serverFetchGeneration) return;
      final quickConnectStatus = (await api.quickConnectEnabled()).body ?? false;
      if (generation != _serverFetchGeneration) return;
      final branding = await api.getBranding();
      if (generation != _serverFetchGeneration) return;
      final serverResponse = await api.systemInfoPublicGet();
      if (generation != _serverFetchGeneration) return;
      final serverId = serverResponse.body?.id ?? "";
      state = state.copyWith(
        errorMessage: null,
        screen: quickConnectStatus ? LoginScreenType.code : LoginScreenType.login,
        serverLoginModel: newLoginModel.copyWith(
          tempCredentials: newCredentials.copyWith(
            serverName: serverResponse.body?.serverName ?? "",
            serverId: serverId,
          ),
          accounts: publicUsers,
          hasQuickConnect: quickConnectStatus,
          serverMessage: branding.body?.loginDisclaimer,
        ),
        loading: false,
      );

      final seerrUrl = _findSeerrUrlForServer(serverId);
      setTempSeerrUrl(seerrUrl);
    } catch (e) {
      if (generation != _serverFetchGeneration) return;
      state = state.copyWith(
        errorMessage: localContext?.localized.invalidUrl,
        loading: false,
      );
      FladderSnack.show(localContext?.localized.unableToConnectHost ?? "");
    }
  }

  Future<Response<List<AccountModel>>?> getPublicUsers() async {
    try {
      state = state.copyWith(loading: true);
      final credentials = state.serverLoginModel?.tempCredentials;
      if (credentials == null) return null;
      var response = await api.usersPublicGet(credentials);
      if (response.isSuccessful && response.body != null) {
        var models = response.body ?? [];
        return response.copyWith(body: models.toList());
      }
      state = state.copyWith(
        serverLoginModel: state.serverLoginModel?.copyWith(
          accounts: response.body ?? [],
        ),
      );
      return response.copyWith(body: []);
    } catch (e) {
      return null;
    } finally {
      state = state.copyWith(loading: false);
    }
  }

  Future<ApiResult<AccountModel>> authenticateUsingSecret(String secret) async {
    clearAllProviders();
    var response = await api.quickConnectAuthenticate(secret);
    return _createAccountModel(response).apiResult;
  }

  Future<Response<AccountModel>?> authenticateByName(String userName, String password) async {
    clearAllProviders();
    var response = await api.usersAuthenticateByNamePost(userName: userName, password: password);
    return _createAccountModel(response);
  }

  Future<Response<AccountModel>> _createAccountModel(Response<AuthenticationResult> response) async {
    CredentialsModel? credentials = state.serverLoginModel?.tempCredentials;
    if (credentials == null) return Response(response.base, null);
    if (response.isSuccessful && (response.body?.accessToken?.isNotEmpty ?? false)) {
      var serverResponse = await api.systemInfoPublicGet();
      credentials = credentials.copyWith(
        token: response.body?.accessToken ?? "",
        serverId: response.body?.serverId ?? "",
        serverName: serverResponse.body?.serverName ?? "",
      );
      var imageUrl = ref.read(imageUtilityProvider).getUserImageUrl(response.body?.user?.id ?? "");
      final loggedIn = AccountModel(
        name: response.body?.user?.name ?? "",
        id: response.body?.user?.id ?? "",
        avatar: imageUrl,
        credentials: credentials,
        lastUsed: DateTime.now(),
      );
      final existing = ref.read(sharedUtilityProvider).getAccounts().where(loggedIn.sameIdentity).firstOrNull;
      final newUser = existing?.copyWith(
            name: loggedIn.name,
            avatar: loggedIn.avatar,
            credentials: credentials.copyWith(localUrl: credentials.localUrl ?? existing.credentials.localUrl),
            lastUsed: loggedIn.lastUsed,
            authMethod: Authentication.autoLogin,
            localPin: "",
          ) ??
          loggedIn;
      await ref.read(sharedUtilityProvider).addAccount(newUser);
      ref.read(userProvider.notifier).userState = newUser;
      final currentAccounts = getSavedAccounts();

      state = state.copyWith(
        accounts: currentAccounts,
        serverLoginModel: state.hasBaseUrl ? state.serverLoginModel : null,
      );

      return Response(response.base, newUser);
    }
    return Response(response.base, null);
  }

  Future<Response?> logOutUser() async {
    final currentUser = ref.read(userProvider);
    state = state.copyWith(serverLoginModel: state.hasBaseUrl ? state.serverLoginModel : null);
    try {
      await ref.read(videoPlayerProvider).stop();
    } catch (_) {
      // Ignore stop errors if no player is active
    }
    try {
      await ref.read(seerrApiProvider).logout();
    } catch (_) {
      // Ignore logout errors for seerr
    }
    await ref.read(sharedUtilityProvider).removeAccount(currentUser);
    clearAllProviders();
    return null;
  }

  Future<void> switchUser() async => clearAllProviders();

  void clearAllProviders() {
    final container = ref.container;
    container.read(dashboardProvider.notifier).clear();
    container.read(viewsProvider.notifier).clear();
    container.read(favouritesProvider.notifier).clear();
    container.read(userProvider.notifier).clear();
    container.read(libraryScreenProvider.notifier).clear();
    container.read(seerrDashboardProvider.notifier).clear();
    container.read(musicDashboardProvider.notifier).clear();
    container.invalidate(seerrUserProvider);
    container.invalidate(seerrSearchProvider);
    container.invalidate(seerrDashboardSummaryProvider);
    container.invalidate(liveTvProvider);
  }

  Future<void> setServer(String server) async {
    if (state.hasBaseUrl) {
      if (!await _hasLocalNetworkPermission(FladderConfig.baseUrl!)) return;
      await _fetchServerInfo(FladderConfig.baseUrl!);
      return;
    }
    final trimmed = server.trim();
    if (trimmed.isEmpty) return;
    if (!await _hasLocalNetworkPermission(trimmed)) return;
    final result = await probeAndNormalizeUrl(trimmed, probeJellyfinUrl);
    if (result.url.isEmpty) {
      state = state.copyWith(
        errorMessage: localContext?.localized.invalidUrl,
        loading: false,
      );
      return;
    }
    await _fetchServerInfo(result.url);
  }

  Future<bool> _hasLocalNetworkPermission(String url) async {
    return ensureLocalNetworkPermission(url, localContext);
  }

  List<AccountModel> getSavedAccounts() {
    state = state.copyWith(accounts: ref.read(sharedUtilityProvider).getAccounts());
    return state.accounts;
  }

  void reOrderUsers(int oldIndex, int newIndex) {
    final accounts = state.accounts.toList();
    accounts.reorderInPlace(oldIndex, newIndex);
    state = state.copyWith(accounts: accounts);
    ref.read(sharedUtilityProvider).saveAccounts(accounts);
  }

  void addNewUser() {
    state = state.copyWith(
      screen: LoginScreenType.login,
    );
  }

  void goUserSelect() {
    state = state.copyWith(
      serverLoginModel: state.hasBaseUrl ? state.serverLoginModel : null,
      screen: LoginScreenType.users,
    );
  }

  String? _findSeerrUrlForServer(String? serverId) {
    if (FladderConfig.seerrBaseUrl?.isNotEmpty == true) {
      return FladderConfig.seerrBaseUrl;
    }
    if (serverId == null || serverId.isEmpty) return null;
    final matches = state.accounts.where(
      (account) =>
          account.credentials.serverId == serverId && (account.seerrCredentials?.serverUrl.isNotEmpty ?? false),
    );

    if (matches.isEmpty) return null;

    final sorted = matches.toList()..sort((a, b) => b.lastUsed.compareTo(a.lastUsed));

    return sorted.first.seerrCredentials?.serverUrl;
  }

  void setTempSeerrUrl(String? url) {
    state = state.copyWith(tempSeerrUrl: url?.trim().isEmpty == true ? null : url?.trim());
  }

  void setTempSeerrSessionCookie(String? cookie) {
    state = state.copyWith(tempSeerrSessionCookie: cookie?.trim().isEmpty == true ? null : cookie?.trim());
  }
}
