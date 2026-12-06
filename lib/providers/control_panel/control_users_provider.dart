import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'control_users_provider.freezed.dart';
part 'control_users_provider.g.dart';

@riverpod
class ControlUsers extends _$ControlUsers {
  JellyService get api => ref.read(jellyApiProvider);

  @override
  ControlUsersModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    return ControlUsersModel();
  }

  Future<void> fetchUsers() async {
    final users = (await api.getAllUsers()).body ?? [];
    if (!ref.mounted) return;
    state = state.copyWith(users: users);
  }

  Future<void> updateSelectedUserPolicy(UserPolicy? policy) async {
    if (state.selectedUser == null || policy == null) return;
    state = state.copyWith(
      editingPolicy: policy,
    );
  }

  Future<String?> saveUserPolicy() async {
    final selectedUser = state.selectedUser;
    final editingPolicy = state.editingPolicy;
    if (selectedUser == null || editingPolicy == null) return null;
    final response = await api.setUserPolicy(id: selectedUser.id, policy: editingPolicy);
    return response.isSuccessful ? null : "${response.statusCode}: ${response.error ?? response.body}";
  }

  Future<void> startEditingUser(AccountModel user) async {
    state = state.copyWith(selectedUser: user);
  }

  Future<void> fetchSpecificUser(String? userId) async {
    if (userId == null) return;
    final user = (await api.getAllUsers()).body;
    if (!ref.mounted) return;
    if (user != null) {
      final selectedUser = user.firstWhereOrNull((element) => element.id == userId);
      final devices = (await api.api.devicesGet()).body?.items ?? [];
      if (!ref.mounted) return;
      final parentalRatings = await api.getParentalRatings();
      if (!ref.mounted) return;
      final virtualFolders = (await api.libraryVirtualFoldersGet()).body ?? [];
      if (!ref.mounted) return;
      final libraries = virtualFolders
          .map((e) => ViewModel.fromVirtualFolder(
                e,
                ref,
              ))
          .toList();
      state = state.copyWith(
        selectedUser: selectedUser,
        editingPolicy: selectedUser?.policy,
        availableDevices: devices,
        parentalRatings: parentalRatings,
        views: libraries,
      );
    }
  }

  Future<String?> deleteUser(String userId) async {
    final response = await api.deleteUser(userId);
    if (!ref.mounted) return null;
    if (response.isSuccessful) {
      await fetchUsers();
      return null;
    }
    return "${response.statusCode}: ${response.error ?? response.body}";
  }

  Future<String?> createUser(
    String userName,
    String password, {
    required bool enableAllFolders,
    required List<String> enabledFolders,
  }) async {
    final trimmedName = userName.trim();
    if (trimmedName.isEmpty) {
      return "Username cannot be empty";
    }
    final response = await api.createNewUser(
      CreateUserByName(name: trimmedName, password: password),
    );
    if (!ref.mounted) return null;
    if (!response.isSuccessful || response.body == null) {
      return "${response.statusCode}: ${response.error ?? response.bodyString}";
    }
    final newUser = response.body!;
    if (newUser.id != null && newUser.policy != null) {
      final policyResponse = await api.setUserPolicy(
        id: newUser.id!,
        policy: newUser.policy!.copyWith(
          enableAllFolders: enableAllFolders,
          enabledFolders: enabledFolders,
        ),
      );
      if (!ref.mounted) return null;
      if (!policyResponse.isSuccessful) {
        return "${policyResponse.statusCode}: ${policyResponse.error ?? policyResponse.bodyString}";
      }
    }
    await fetchUsers();
    return null;
  }

  Future<String?> setUserPassword(
    String? userId, {
    required String current,
    required String newPassword,
    required String confirmPassword,
  }) async {
    if (userId == null) return "No user selected";
    final response = await api.setNewPassword(
      userId: userId,
      currentPassword: current,
      newPassword: newPassword,
      confirmPassword: confirmPassword,
    );
    return response.isSuccessful ? null : "${response.statusCode}: ${response.error ?? response.bodyString}";
  }

  Future<bool> resetUserPassword() async {
    final userId = state.selectedUser?.id;
    if (userId == null) return false;
    final response = await api.resetPassword(
      userId: userId,
    );
    return response.isSuccessful;
  }
}

@Freezed(copyWith: true)
abstract class ControlUsersModel with _$ControlUsersModel {
  factory ControlUsersModel({
    @Default([]) List<AccountModel> users,
    @Default([]) List<ViewModel> views,
    AccountModel? selectedUser,
    UserPolicy? editingPolicy,
    List<DeviceInfoDto>? availableDevices,
    List<ParentalRating>? parentalRatings,
  }) = _ControlUsersModel;
}
