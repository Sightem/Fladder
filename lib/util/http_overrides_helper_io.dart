import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:fladder/util/network_http_config.dart';

/// Returns true only when self-signed certificates are enabled AND [host]:[port]
/// belongs to a registered Jellyfin/Seerr server origin.
@visibleForTesting
bool shouldTrustBadCertificateForHost(String host, int port) {
  if (!NetworkHttpConfig.allowSelfSignedCerts) return false;
  if (host.isEmpty) return false;
  return NetworkHttpConfig.isRegisteredOrigin(
    Uri(scheme: 'https', host: host, port: port),
  );
}

/// Whether custom [HttpOverrides] TLS certificate trust is supported on this platform.
const bool isTlsOverrideSupported = true;

HttpOverrides? _originalHttpOverrides;
bool _originalCaptured = false;

class _FladderHttpOverrides extends HttpOverrides {
  _FladderHttpOverrides(this.parent);

  final HttpOverrides? parent;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = parent != null ? parent!.createHttpClient(context) : super.createHttpClient(context);
    client.badCertificateCallback = (X509Certificate cert, String host, int port) {
      return shouldTrustBadCertificateForHost(host, port);
    };
    return client;
  }
}

/// Applies or restores [HttpOverrides.global] so self-signed / custom CA TLS
/// certificates are trusted when [allowSelfSignedCerts] is `true`.
void applyTlsTrustOverride({required bool allowSelfSignedCerts}) {
  NetworkHttpConfig.allowSelfSignedCerts = allowSelfSignedCerts;
  if (!_originalCaptured) {
    final current = HttpOverrides.current;
    if (current is! _FladderHttpOverrides) {
      _originalHttpOverrides = current;
    }
    _originalCaptured = true;
  }

  if (allowSelfSignedCerts) {
    HttpOverrides.global = _FladderHttpOverrides(_originalHttpOverrides);
  } else {
    HttpOverrides.global = _originalHttpOverrides;
  }
}

/// Creates a live-updating [http.Client] that picks up [NetworkHttpConfig]
/// changes without requiring long-lived Chopper services to recreate clients.
http.Client createFladderHttpClient({
  bool attachCustomHeadersForRegisteredOrigins = false,
  bool attachCustomHeadersAlways = false,
  bool withCredentials = false,
}) {
  return _FladderIoHttpClient(
    attachCustomHeadersForRegisteredOrigins: attachCustomHeadersForRegisteredOrigins,
    attachCustomHeadersAlways: attachCustomHeadersAlways,
  );
}

class _FladderIoHttpClient extends http.BaseClient {
  _FladderIoHttpClient({
    required this.attachCustomHeadersForRegisteredOrigins,
    required this.attachCustomHeadersAlways,
  })  : _cachedAllowSelfSigned = NetworkHttpConfig.allowSelfSignedCerts,
        _inner = http.Client();

  final bool attachCustomHeadersForRegisteredOrigins;
  final bool attachCustomHeadersAlways;

  bool _cachedAllowSelfSigned;
  http.Client _inner;
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (_closed) {
      throw StateError('HTTP request made after client was closed.');
    }

    final currentTlsSetting = NetworkHttpConfig.allowSelfSignedCerts;
    if (currentTlsSetting != _cachedAllowSelfSigned) {
      _inner.close();
      _inner = http.Client();
      _cachedAllowSelfSigned = currentTlsSetting;
    }

    final shouldAttachHeaders = attachCustomHeadersAlways ||
        (attachCustomHeadersForRegisteredOrigins && NetworkHttpConfig.isRegisteredOrigin(request.url));
    if (shouldAttachHeaders && NetworkHttpConfig.customHeaders.isNotEmpty) {
      final existingLowerKeys = request.headers.keys.map((k) => k.toLowerCase()).toSet();
      for (final entry in NetworkHttpConfig.customHeaders.entries) {
        if (!existingLowerKeys.contains(entry.key.toLowerCase())) {
          request.headers[entry.key] = entry.value;
        }
      }
    }

    return _inner.send(request);
  }

  @override
  void close() {
    if (!_closed) {
      _closed = true;
      _inner.close();
    }
    super.close();
  }
}
