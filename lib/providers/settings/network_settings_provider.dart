import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/util/http_overrides_helper.dart';
import 'package:fladder/util/network_http_config.dart';

/// Persisted TLS trust and custom HTTP header preferences.
class NetworkSettingsState {
  static const String allowSelfSignedCertsKey = 'networkAllowSelfSignedCerts';
  static const String customHeadersKey = 'networkCustomHeaders';
  static const String maskedHeaderKeysKey = 'networkMaskedHeaderKeys';

  final bool allowSelfSignedCerts;
  final Map<String, String> customHeaders;
  final Set<String> maskedHeaderKeys;

  const NetworkSettingsState({
    this.allowSelfSignedCerts = false,
    this.customHeaders = const <String, String>{},
    this.maskedHeaderKeys = const <String>{},
  });

  factory NetworkSettingsState.fromSharedPreferences(SharedPreferences prefs) {
    final allowSelfSigned = prefs.getBool(allowSelfSignedCertsKey) ?? false;
    final headers = <String, String>{};
    final rawHeaders = prefs.getString(customHeadersKey);
    if (rawHeaders != null && rawHeaders.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHeaders);
        if (decoded is Map<String, dynamic>) {
          for (final entry in decoded.entries) {
            final key = entry.key.trim();
            final value = entry.value?.toString() ?? '';
            if (NetworkHttpConfig.validateHeaderName(key) == null &&
                NetworkHttpConfig.validateHeaderValue(value) == null) {
              headers[key] = value;
            }
          }
        }
      } catch (_) {}
    }

    final maskedKeys = <String>{};
    final rawMasked = prefs.getStringList(maskedHeaderKeysKey);
    if (rawMasked != null) {
      maskedKeys.addAll(rawMasked.where((key) => headers.containsKey(key)));
    }

    return NetworkSettingsState(
      allowSelfSignedCerts: allowSelfSigned,
      customHeaders: Map<String, String>.unmodifiable(headers),
      maskedHeaderKeys: Set<String>.unmodifiable(maskedKeys),
    );
  }

  bool isHeaderMasked(String key) => maskedHeaderKeys.contains(key);

  NetworkSettingsState copyWith({
    bool? allowSelfSignedCerts,
    Map<String, String>? customHeaders,
    Set<String>? maskedHeaderKeys,
  }) {
    return NetworkSettingsState(
      allowSelfSignedCerts: allowSelfSignedCerts ?? this.allowSelfSignedCerts,
      customHeaders: customHeaders != null ? Map<String, String>.unmodifiable(customHeaders) : this.customHeaders,
      maskedHeaderKeys:
          maskedHeaderKeys != null ? Set<String>.unmodifiable(maskedHeaderKeys) : this.maskedHeaderKeys,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is NetworkSettingsState &&
        other.allowSelfSignedCerts == allowSelfSignedCerts &&
        const MapEquality<String, String>().equals(other.customHeaders, customHeaders) &&
        const SetEquality<String>().equals(other.maskedHeaderKeys, maskedHeaderKeys);
  }

  @override
  int get hashCode => Object.hash(
        allowSelfSignedCerts,
        const MapEquality<String, String>().hash(customHeaders),
        const SetEquality<String>().hash(maskedHeaderKeys),
      );
}

final networkSettingsProvider = StateNotifierProvider<NetworkSettingsNotifier, NetworkSettingsState>((ref) {
  return NetworkSettingsNotifier(ref);
});

/// Manages [NetworkSettingsState] persistence, live [HttpOverrides], and
/// runtime header synchronization.
class NetworkSettingsNotifier extends StateNotifier<NetworkSettingsState> {
  NetworkSettingsNotifier(this.ref) : super(_loadInitial(ref)) {
    _syncRuntimeConfig();
  }

  final Ref ref;

  static NetworkSettingsState _loadInitial(Ref ref) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      return NetworkSettingsState.fromSharedPreferences(prefs);
    } catch (_) {
      return const NetworkSettingsState();
    }
  }

  void setAllowSelfSignedCerts(bool allow) {
    if (state.allowSelfSignedCerts == allow) return;
    state = state.copyWith(allowSelfSignedCerts: allow);
    _syncRuntimeConfig();
    _persist();
  }

  /// Adds or updates a custom header after validating its name and value.
  /// Returns a validation error message, or `null` on success.
  String? setCustomHeader(String rawKey, String rawValue, {bool? mask}) {
    final key = rawKey.trim();
    final value = rawValue.trim();

    final nameError = NetworkHttpConfig.validateHeaderName(key);
    if (nameError != null) return nameError;
    final valueError = NetworkHttpConfig.validateHeaderValue(value);
    if (valueError != null) return valueError;

    final updatedHeaders = Map<String, String>.from(state.customHeaders);
    final updatedMasked = Set<String>.from(state.maskedHeaderKeys);

    final lowerKey = key.toLowerCase();
    final existingKeys = updatedHeaders.keys.where((k) => k.toLowerCase() == lowerKey).toList();
    var wasMasked = false;
    for (final existing in existingKeys) {
      wasMasked = wasMasked || updatedMasked.remove(existing);
      updatedHeaders.remove(existing);
    }

    updatedHeaders[key] = value;
    final shouldMask = mask ?? (wasMasked || NetworkHttpConfig.looksLikeSecretHeaderKey(key));
    if (shouldMask) {
      updatedMasked.add(key);
    }

    state = state.copyWith(
      customHeaders: updatedHeaders,
      maskedHeaderKeys: updatedMasked,
    );
    _syncRuntimeConfig();
    _persist();
    return null;
  }

  void removeCustomHeader(String key) {
    if (!state.customHeaders.containsKey(key)) return;
    final updatedHeaders = Map<String, String>.from(state.customHeaders)..remove(key);
    final updatedMasked = Set<String>.from(state.maskedHeaderKeys)..remove(key);
    state = state.copyWith(
      customHeaders: updatedHeaders,
      maskedHeaderKeys: updatedMasked,
    );
    _syncRuntimeConfig();
    _persist();
  }

  void toggleHeaderMask(String key) {
    if (!state.customHeaders.containsKey(key)) return;
    final updatedMasked = Set<String>.from(state.maskedHeaderKeys);
    if (!updatedMasked.add(key)) {
      updatedMasked.remove(key);
    }
    state = state.copyWith(maskedHeaderKeys: updatedMasked);
    _persist();
  }

  void clearCustomHeaders() {
    if (state.customHeaders.isEmpty && state.maskedHeaderKeys.isEmpty) return;
    state = state.copyWith(
      customHeaders: const <String, String>{},
      maskedHeaderKeys: const <String>{},
    );
    _syncRuntimeConfig();
    _persist();
  }

  void _syncRuntimeConfig() {
    NetworkHttpConfig.customHeaders = state.customHeaders;
    applyTlsTrustOverride(allowSelfSignedCerts: state.allowSelfSignedCerts);
  }

  void _persist() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      prefs.setBool(NetworkSettingsState.allowSelfSignedCertsKey, state.allowSelfSignedCerts);
      prefs.setString(NetworkSettingsState.customHeadersKey, jsonEncode(state.customHeaders));
      prefs.setStringList(NetworkSettingsState.maskedHeaderKeysKey, state.maskedHeaderKeys.toList());
    } catch (_) {}
  }
}
