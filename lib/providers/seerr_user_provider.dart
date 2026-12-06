import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

part 'seerr_user_provider.g.dart';

@riverpod
class SeerrUser extends _$SeerrUser {
  @override
  SeerrUserModel? build() {
    _fetchUser();
    return null;
  }

  bool _canQuerySeerr() {
    final creds = ref.read(userProvider)?.seerrCredentials;
    final isOffline = ref.read(offlineStateProvider);
    return SeerrHelpers.isConfigured(creds) && !isOffline;
  }

  Future<void> _fetchUser() async {
    if (!_canQuerySeerr()) return;
    try {
      final api = ref.read(seerrApiProvider);
      final response = await api.me();
      if (!ref.mounted) return;
      if (response.isSuccessful && response.body is SeerrUserModel) {
        state = response.body as SeerrUserModel;
      }
    } catch (_) {
      // Ignore transient network/configuration failures when probing Seerr user.
    }
  }

  Future<SeerrUserModel?> refreshUser() async {
    if (!_canQuerySeerr()) return null;
    try {
      final api = ref.read(seerrApiProvider);
      final response = await api.me();
      if (response.isSuccessful && response.body is SeerrUserModel) {
        if (ref.mounted) state = response.body as SeerrUserModel;
        return response.body as SeerrUserModel;
      }
    } catch (_) {
      // Ignore transient network/configuration failures.
    }
    return null;
  }

  void clearUser() {
    state = null;
  }
}
