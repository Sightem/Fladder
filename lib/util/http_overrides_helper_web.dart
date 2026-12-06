import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import 'package:fladder/util/network_http_config.dart';

/// Custom [HttpOverrides] TLS trust is browser-managed on Web.
const bool isTlsOverrideSupported = false;

/// Web no-op for TLS certificate trust overrides.
void applyTlsTrustOverride({required bool allowSelfSignedCerts}) {
  NetworkHttpConfig.allowSelfSignedCerts = false;
}

/// Creates a Web-compatible [http.Client] that attaches configured custom headers.
http.Client createFladderHttpClient({
  bool attachCustomHeadersForRegisteredOrigins = false,
  bool attachCustomHeadersAlways = false,
  bool withCredentials = false,
}) {
  return _FladderWebHttpClient(
    inner: withCredentials ? (BrowserClient()..withCredentials = true) : http.Client(),
    attachCustomHeadersForRegisteredOrigins: attachCustomHeadersForRegisteredOrigins,
    attachCustomHeadersAlways: attachCustomHeadersAlways,
  );
}

class _FladderWebHttpClient extends http.BaseClient {
  _FladderWebHttpClient({
    required http.Client inner,
    required this.attachCustomHeadersForRegisteredOrigins,
    required this.attachCustomHeadersAlways,
  }) : _inner = inner;

  final http.Client _inner;
  final bool attachCustomHeadersForRegisteredOrigins;
  final bool attachCustomHeadersAlways;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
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
    _inner.close();
    super.close();
  }
}
