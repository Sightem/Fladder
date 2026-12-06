import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/seerr_helpers.dart';

part 'seerr_user_provider.g.dart';

@riverpod
class SeerrUser extends _$SeerrUser {
  int _requestToken = 0;

  @override
  SeerrUserModel? build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
    final token = ++_requestToken;
    Future<void>.microtask(() => _fetchUser(token));
    return null;
  }

  bool _canQuerySeerr() {
    final creds = ref.read(userProvider)?.seerrCredentials;
    final isOffline = ref.read(offlineStateProvider);
    return SeerrHelpers.isConfigured(creds) && !isOffline;
  }

  Future<void> _fetchUser(int token) async {
    if (!ref.mounted || token != _requestToken) return;
    if (!_canQuerySeerr()) return;
    try {
      final api = ref.read(seerrApiProvider);
      final response = await api.me();
      if (!ref.mounted || token != _requestToken) return;
      if (response.isSuccessful && response.body is SeerrUserModel) {
        state = response.body;
      }
    } catch (_) {
      // Ignore transient network/configuration failures when probing Seerr user.
    }
  }

  Future<SeerrUserModel?> refreshUser() async {
    final token = ++_requestToken;
    final creds = ref.read(userProvider)?.seerrCredentials;
    if (!SeerrHelpers.isConfigured(creds)) {
      if (ref.mounted) state = null;
      return null;
    }
    if (ref.read(offlineStateProvider)) {
      return state;
    }
    try {
      final api = ref.read(seerrApiProvider);
      final response = await api.me();
      if (!ref.mounted || token != _requestToken) return null;
      if (response.isSuccessful && response.body is SeerrUserModel) {
        state = response.body;
        return response.body;
      }
      if (response.statusCode == 401 || response.statusCode == 403) {
        state = null;
      }
    } catch (_) {
      // Ignore transient network/configuration failures.
    }
    return null;
  }

  void clearUser() {
    ++_requestToken;
    state = null;
  }
}
