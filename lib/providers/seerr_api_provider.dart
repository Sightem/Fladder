import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/providers/seerr_service_provider.dart';
import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_http_transport.dart';

part 'seerr_api_provider.g.dart';

/// Shared HTTP transport for all Seerr providers ([seerrApiProvider] and
/// [seerrExtendedApiProvider]).
///
/// Keyed on `(user?.id, user?.seerrCredentials)` so switching Jellyfin accounts
/// or editing Seerr credentials cleanly tears down the previous HTTP client and
/// clears the poster cache even when two accounts share a preset base URL or
/// browser-managed session cookie.
final seerrTransportProvider = Provider<SeerrHttpTransport>((Ref ref) {
  ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));

  final transport = SeerrHttpTransport(
    readCredentials: () => ref.read(userProvider)?.seerrCredentials,
    readGlobalHeaders: () => ref.read(networkSettingsProvider).customHeaders,
  );
  ref.onDispose(transport.dispose);
  return transport;
});

@Riverpod(keepAlive: true)
class SeerrApi extends _$SeerrApi {
  @override
  SeerrService build() {
    final transport = ref.watch(seerrTransportProvider);
    return SeerrService(ref, transport);
  }
}
