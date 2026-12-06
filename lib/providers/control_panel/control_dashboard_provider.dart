import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as jelly;
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'control_dashboard_provider.freezed.dart';
part 'control_dashboard_provider.g.dart';

@riverpod
class ControlDashboard extends _$ControlDashboard {
  JellyService get api => ref.read(jellyApiProvider);

  @override
  ControlDashboardModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    return ControlDashboardModel();
  }

  Future<void> refreshDashboard() async {
    try {
      final serverInfoResponse = await api.systemInfoGet();
      if (!ref.mounted) return;
      final serverInfo = serverInfoResponse.body;
      if (!serverInfoResponse.isSuccessful || serverInfo == null) return;
      final itemCounts = (await api.systemInfoCounts()).body;
      if (!ref.mounted) return;
      final storageInfo = (await api.getStorage()).body;
      if (!ref.mounted) return;

      state = ControlDashboardModel(
        serverName: serverInfo.serverName,
        serverVersion: serverInfo.version,
        webVersion: null,
        isShuttingDown: serverInfo.isShuttingDown ?? false,
        itemCounts: itemCounts,
        storagePaths: storageInfo,
      );
    } catch (e, stackTrace) {
      log('Failed to refresh control dashboard', error: e, stackTrace: stackTrace);
    }
  }

  Future<String?> restartServer() async {
    final response = await api.api.systemRestartPost();
    if (!ref.mounted) return null;
    if (response.isSuccessful) {
      state = state.copyWith(isShuttingDown: true);
      return null;
    }
    return "${response.statusCode}: ${response.error ?? response.body}";
  }

  Future<String?> shutdownServer() async {
    final response = await api.api.systemShutdownPost();
    if (!ref.mounted) return null;
    if (response.isSuccessful) {
      state = state.copyWith(isShuttingDown: true);
      return null;
    }
    return "${response.statusCode}: ${response.error ?? response.body}";
  }

  Future<String?> refreshLibrary() async {
    final response = await api.api.libraryRefreshPost();
    if (!ref.mounted) return null;
    if (response.isSuccessful) {
      return null;
    }
    return "${response.statusCode}: ${response.error ?? response.body}";
  }
}

@Freezed(copyWith: true)
abstract class ControlDashboardModel with _$ControlDashboardModel {
  factory ControlDashboardModel({
    String? serverName,
    String? serverVersion,
    String? webVersion,
    @Default(false) bool isShuttingDown,
    jelly.ItemCounts? itemCounts,
    jelly.SystemStorageDto? storagePaths,
  }) = _ControlDashboardModel;
}
