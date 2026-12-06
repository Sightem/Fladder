import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/util/external_player_launcher.dart';

void main() {
  group('buildDirectStreamUrl', () {
    test('builds Static=true stream URL with api_key and mediaSourceId', () {
      final url = buildDirectStreamUrl(
        baseUrl: 'https://media.example.com/jellyfin/',
        itemId: 'item-123',
        token: 'tok-abc',
        mediaSourceId: 'source-456',
      );

      expect(
        url,
        'https://media.example.com/jellyfin/Videos/item-123/stream'
        '?Static=true&mediaSourceId=source-456&api_key=tok-abc',
      );
    });

    test('falls back to itemId when mediaSourceId is null or empty', () {
      final url = buildDirectStreamUrl(
        baseUrl: 'http://192.168.1.10:8096',
        itemId: 'movie-1',
        token: 'tok-xyz',
      );

      expect(
        url,
        'http://192.168.1.10:8096/Videos/movie-1/stream'
        '?Static=true&mediaSourceId=movie-1&api_key=tok-xyz',
      );
    });

    test('returns null when required parameters are empty', () {
      expect(buildDirectStreamUrl(baseUrl: '', itemId: 'id', token: 'tok'), isNull);
      expect(buildDirectStreamUrl(baseUrl: 'https://jf.test', itemId: '', token: 'tok'), isNull);
      expect(buildDirectStreamUrl(baseUrl: 'https://jf.test', itemId: 'id', token: ''), isNull);
    });
  });

  group('buildExternalPlayerUri', () {
    const httpsStream =
        'https://media.example.com/Videos/movie-1/stream?Static=true&mediaSourceId=movie-1&api_key=tok-123';
    const httpStream =
        'http://192.168.1.25:8096/Videos/ep-1/stream?Static=true&mediaSourceId=ep-1&api_key=tok-123';

    test('builds Apple x-callback URLs for Infuse, VLC, Outplayer, and SenPlayer', () {
      final encodedHttps = Uri.encodeComponent(httpsStream);

      expect(
        buildExternalPlayerUri(ExternalPlayerId.infuse, httpsStream).toString(),
        'infuse://x-callback-url/play?url=$encodedHttps',
      );
      expect(
        buildExternalPlayerUri(ExternalPlayerId.vlcApple, httpsStream).toString(),
        'vlc-x-callback://x-callback-url/stream?url=$encodedHttps',
      );
      expect(
        buildExternalPlayerUri(ExternalPlayerId.outplayer, httpsStream).toString(),
        'outplayer://x-callback-url/play?url=$encodedHttps',
      );
      expect(
        buildExternalPlayerUri(ExternalPlayerId.senplayer, httpsStream).toString(),
        'senplayer://x-callback-url/play?url=$encodedHttps',
      );
    });

    test('builds Android VLC URL cleanly for HTTP and preserves valid HTTPS fallback', () {
      final httpVlc = buildExternalPlayerUri(ExternalPlayerId.vlcAndroid, httpStream);
      expect(
        httpVlc.toString(),
        'vlc://192.168.1.25:8096/Videos/ep-1/stream?Static=true&mediaSourceId=ep-1&api_key=tok-123',
      );

      final httpsVlc = buildExternalPlayerUri(ExternalPlayerId.vlcAndroid, httpsStream);
      expect(httpsVlc.toString(), httpsStream);
    });

    test('returns stream URI for system chooser/default and null for copyUrl or invalid URLs', () {
      expect(buildExternalPlayerUri(ExternalPlayerId.systemChooser, httpsStream).toString(), httpsStream);
      expect(buildExternalPlayerUri(ExternalPlayerId.systemDefault, httpsStream).toString(), httpsStream);
      expect(buildExternalPlayerUri(ExternalPlayerId.copyUrl, httpsStream), isNull);
      expect(buildExternalPlayerUri(ExternalPlayerId.infuse, ''), isNull);
      expect(buildExternalPlayerUri(ExternalPlayerId.infuse, 'not-a-url'), isNull);
    });
  });

  group('externalPlayerOptionsForPlatform', () {
    test('returns Apple options on iOS and macOS', () {
      for (final platform in <TargetPlatform>[TargetPlatform.iOS, TargetPlatform.macOS]) {
        final ids = externalPlayerOptionsForPlatform(platform: platform, isWeb: false).map((o) => o.id).toList();
        expect(
          ids,
          <ExternalPlayerId>[
            ExternalPlayerId.infuse,
            ExternalPlayerId.vlcApple,
            ExternalPlayerId.outplayer,
            ExternalPlayerId.senplayer,
            ExternalPlayerId.copyUrl,
          ],
        );
      }
    });

    test('returns Android options on Android', () {
      final ids = externalPlayerOptionsForPlatform(
        platform: TargetPlatform.android,
        isWeb: false,
      ).map((o) => o.id).toList();
      expect(
        ids,
        <ExternalPlayerId>[
          ExternalPlayerId.vlcAndroid,
          ExternalPlayerId.systemChooser,
          ExternalPlayerId.copyUrl,
        ],
      );
    });

    test('returns desktop/web fallback options on Linux, Windows, and Web', () {
      for (final platform in <TargetPlatform>[TargetPlatform.linux, TargetPlatform.windows]) {
        final ids = externalPlayerOptionsForPlatform(platform: platform, isWeb: false).map((o) => o.id).toList();
        expect(ids, <ExternalPlayerId>[ExternalPlayerId.systemDefault, ExternalPlayerId.copyUrl]);
      }
      final webIds = externalPlayerOptionsForPlatform(platform: TargetPlatform.iOS, isWeb: true)
          .map((o) => o.id)
          .toList();
      expect(webIds, <ExternalPlayerId>[ExternalPlayerId.systemDefault, ExternalPlayerId.copyUrl]);
    });
  });
}
