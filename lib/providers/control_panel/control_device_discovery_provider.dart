import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/user_provider.dart';

part 'control_device_discovery_provider.freezed.dart';
part 'control_device_discovery_provider.g.dart';

@Freezed(copyWith: true)
abstract class ControlDeviceDiscoveryModel with _$ControlDeviceDiscoveryModel {
  const factory ControlDeviceDiscoveryModel({
    @Default(true) bool isLoading,
    @Default([]) List<TunerHostInfo> devices,
  }) = _ControlDeviceDiscoveryModel;
}

@riverpod
class ControlDeviceDiscovery extends _$ControlDeviceDiscovery {
  String? _lastError;
  String? get lastError => _lastError;

  @override
  ControlDeviceDiscoveryModel build() {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    _lastError = null;
    return const ControlDeviceDiscoveryModel();
  }

  Future<String?> discoverDevices(Future<List<TunerHostInfo>> Function() onDiscover) async {
    _lastError = null;
    state = state.copyWith(isLoading: true);

    try {
      final result = await onDiscover();
      if (!ref.mounted) return null;
      state = state.copyWith(
        isLoading: false,
        devices: result,
      );
      return null;
    } catch (e, stackTrace) {
      log('Failed to discover tuner devices', error: e, stackTrace: stackTrace);
      final errorMsg = e.toString();
      _lastError = errorMsg;
      if (!ref.mounted) return errorMsg;
      state = state.copyWith(
        isLoading: false,
        devices: [],
      );
      return errorMsg;
    }
  }
}
