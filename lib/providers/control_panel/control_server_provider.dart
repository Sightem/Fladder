import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as jelly;
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

part 'control_server_provider.freezed.dart';
part 'control_server_provider.g.dart';

@riverpod
class ControlServer extends _$ControlServer {
  JellyService get api => ref.read(jellyApiProvider);

  jelly.ServerConfiguration? saveConfig;

  @override
  ControlServerModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    saveConfig = null;
    return ControlServerModel();
  }

  Future<void> update(ControlServerModel newModel) async {
    state = newModel;
  }

  Future<String?> save() async {
    return await updateInfo(state);
  }

  Future<void> fetchSettings() async {
    saveConfig = (await api.systemConfigurationGet()).body;
    if (!ref.mounted) return;
    final options = (await api.localizationOptions()).body;
    if (!ref.mounted) return;
    state = state.copyWith(
      name: saveConfig?.serverName ?? "",
      availableLanguages: options,
      quickConnectEnabled: saveConfig?.quickConnectAvailable ?? false,
      cachePath: saveConfig?.cachePath ?? "",
      metaDataPath: saveConfig?.metadataPath ?? "",
      maxConcurrentLibraryScan: saveConfig?.libraryScanFanoutConcurrency,
      maxImageDecodingThreads: saveConfig?.parallelImageEncodingLimit,
    );
  }

  Future<String?> updateInfo(ControlServerModel newModel) async {
    if (saveConfig == null) {
      return "Cannot update control server settings before fetching them.";
    }
    final updatedConfig = saveConfig!.copyWith(
      serverName: newModel.name,
      quickConnectAvailable: newModel.quickConnectEnabled,
      cachePath: newModel.cachePath,
      metadataPath: newModel.metaDataPath,
      libraryScanFanoutConcurrency: newModel.maxConcurrentLibraryScan,
      parallelImageEncodingLimit: newModel.maxImageDecodingThreads,
    );
    final response = await api.api.systemConfigurationPost(body: updatedConfig);
    if (!ref.mounted) return null;
    if (response.isSuccessful) {
      saveConfig = updatedConfig;
      return null;
    }
    return "${response.statusCode}: ${response.error ?? response.body}";
  }
}

@Freezed(copyWith: true)
abstract class ControlServerModel with _$ControlServerModel {
  factory ControlServerModel({
    @Default("") String name,
    jelly.LocalizationOption? language,
    List<jelly.LocalizationOption>? availableLanguages,
    @Default("") String cachePath,
    @Default("") String metaDataPath,
    @Default(false) bool quickConnectEnabled,
    int? maxConcurrentLibraryScan,
    int? maxImageDecodingThreads,
  }) = _ControlServerModel;
}
