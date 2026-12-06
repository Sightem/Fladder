import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/util/http_overrides_helper.dart';
import 'package:fladder/util/network_http_config.dart';

void main() {
  tearDown(() {
    applyTlsTrustOverride(allowSelfSignedCerts: false);
    NetworkHttpConfig.customHeaders = const <String, String>{};
    NetworkHttpConfig.clearRegisteredOriginsForTesting();
  });

  group('NetworkSettingsState & NetworkSettingsNotifier', () {
    test('defaults to disallowing self-signed certs and empty headers', () {
      const state = NetworkSettingsState();
      expect(state.allowSelfSignedCerts, isFalse);
      expect(state.customHeaders, isEmpty);
      expect(state.maskedHeaderKeys, isEmpty);
    });

    test('gracefully ignores corrupt JSON in SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        NetworkSettingsState.allowSelfSignedCertsKey: true,
        NetworkSettingsState.customHeadersKey: '{not valid json',
      });
      final prefs = await SharedPreferences.getInstance();

      final loaded = NetworkSettingsState.fromSharedPreferences(prefs);
      expect(loaded.allowSelfSignedCerts, isTrue);
      expect(loaded.customHeaders, isEmpty);
    });

    test('toggles HttpOverrides.global cleanly when allowSelfSignedCerts changes', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final originalOverrides = HttpOverrides.current;

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
        ],
      );

      expect(container.read(networkSettingsProvider).allowSelfSignedCerts, isFalse);
      expect(identical(HttpOverrides.current, originalOverrides), isTrue);

      container.read(networkSettingsProvider.notifier).setAllowSelfSignedCerts(true);
      expect(container.read(networkSettingsProvider).allowSelfSignedCerts, isTrue);
      expect(prefs.getBool(NetworkSettingsState.allowSelfSignedCertsKey), isTrue);
      expect(NetworkHttpConfig.allowSelfSignedCerts, isTrue);
      expect(identical(HttpOverrides.current, originalOverrides), isFalse);

      container.read(networkSettingsProvider.notifier).setAllowSelfSignedCerts(false);
      expect(container.read(networkSettingsProvider).allowSelfSignedCerts, isFalse);
      expect(prefs.getBool(NetworkSettingsState.allowSelfSignedCertsKey), isFalse);
      expect(NetworkHttpConfig.allowSelfSignedCerts, isFalse);
      expect(identical(HttpOverrides.current, originalOverrides), isTrue);
    });

    test('validates, upserts, masks, persists, and removes custom headers', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
        ],
      );
      final notifier = container.read(networkSettingsProvider.notifier);

      expect(notifier.setCustomHeader('', 'abc'), isNotNull);
      expect(notifier.setCustomHeader('Bad Header', 'abc'), isNotNull);
      expect(notifier.setCustomHeader('Bad:Header', 'abc'), isNotNull);
      expect(notifier.setCustomHeader('X-Test', 'line1\nline2'), isNotNull);

      expect(notifier.setCustomHeader('CF-Access-Client-Id', 'client-id-123'), isNull);
      expect(notifier.setCustomHeader('CF-Access-Client-Secret', 'super-secret-value'), isNull);

      var state = container.read(networkSettingsProvider);
      expect(state.customHeaders['CF-Access-Client-Id'], 'client-id-123');
      expect(state.customHeaders['CF-Access-Client-Secret'], 'super-secret-value');
      expect(state.isHeaderMasked('CF-Access-Client-Id'), isFalse);
      expect(state.isHeaderMasked('CF-Access-Client-Secret'), isTrue);
      expect(NetworkHttpConfig.customHeaders['CF-Access-Client-Secret'], 'super-secret-value');

      // Case-insensitive update preserves single normalized header entry
      expect(notifier.setCustomHeader('cf-access-client-id', 'updated-id', mask: true), isNull);
      state = container.read(networkSettingsProvider);
      expect(state.customHeaders.containsKey('CF-Access-Client-Id'), isFalse);
      expect(state.customHeaders['cf-access-client-id'], 'updated-id');
      expect(state.isHeaderMasked('cf-access-client-id'), isTrue);

      notifier.toggleHeaderMask('cf-access-client-id');
      expect(container.read(networkSettingsProvider).isHeaderMasked('cf-access-client-id'), isFalse);

      // Re-reading from SharedPreferences restores everything
      final reloaded = NetworkSettingsState.fromSharedPreferences(prefs);
      expect(reloaded.customHeaders['cf-access-client-id'], 'updated-id');
      expect(reloaded.customHeaders['CF-Access-Client-Secret'], 'super-secret-value');
      expect(reloaded.isHeaderMasked('CF-Access-Client-Secret'), isTrue);

      notifier.removeCustomHeader('cf-access-client-id');
      expect(container.read(networkSettingsProvider).customHeaders.containsKey('cf-access-client-id'), isFalse);

      notifier.clearCustomHeaders();
      expect(container.read(networkSettingsProvider).customHeaders, isEmpty);
      expect(NetworkHttpConfig.customHeaders, isEmpty);
    });
  });

  group('NetworkHttpConfig helpers', () {
    test('attaches custom headers only for registered server origins', () {
      NetworkHttpConfig.customHeaders = const <String, String>{
        'CF-Access-Client-Id': 'id-1',
        'CF-Access-Client-Secret': 'sec-1',
      };
      NetworkHttpConfig.registerServerUrl('https://media.example.com/jellyfin');
      NetworkHttpConfig.registerServerUrl('http://192.168.1.50:8096');

      expect(
        NetworkHttpConfig.headersForUri(Uri.parse('https://media.example.com/Items/1/Images/Primary')),
        containsPair('CF-Access-Client-Id', 'id-1'),
      );
      expect(
        NetworkHttpConfig.headersForUri(Uri.parse('http://192.168.1.50:8096/Items/1/Images/Primary')),
        containsPair('CF-Access-Client-Secret', 'sec-1'),
      );
      expect(
        NetworkHttpConfig.headersForUri(Uri.parse('https://image.tmdb.org/t/p/original/abc.jpg')),
        isEmpty,
      );
      expect(
        NetworkHttpConfig.headersForUri(Uri.parse('https://api.github.com/repos/DonutWare/Fladder/releases')),
        isEmpty,
      );
    });

    test('preserves Jellyfin MediaBrowser auth under X-Emby-Authorization when Authorization is overridden', () {
      final merged = NetworkHttpConfig.mergeJellyfinAuthHeaders(
        jellyfinAuthHeaders: const <String, String>{
          'authorization': 'MediaBrowser Token="jf-token", Client="Fladder"',
        },
        customHeaders: const <String, String>{
          'Authorization': 'Basic dXNlcjpwYXNz',
          'CF-Access-Client-Id': 'cf-id',
        },
      );

      expect(merged['Authorization'], 'Basic dXNlcjpwYXNz');
      expect(merged['X-Emby-Authorization'], 'MediaBrowser Token="jf-token", Client="Fladder"');
      expect(merged['CF-Access-Client-Id'], 'cf-id');
      expect(merged.containsKey('authorization'), isFalse);
    });

    test('masks secret header values cleanly', () {
      expect(NetworkHttpConfig.looksLikeSecretHeaderKey('CF-Access-Client-Secret'), isTrue);
      expect(NetworkHttpConfig.looksLikeSecretHeaderKey('Authorization'), isTrue);
      expect(NetworkHttpConfig.looksLikeSecretHeaderKey('X-Custom-Header'), isFalse);
      expect(NetworkHttpConfig.maskHeaderValue('abc'), '••••••');
      expect(NetworkHttpConfig.maskHeaderValue('0123456789abcdef'), '••••••••••••');
    });
  });
}
