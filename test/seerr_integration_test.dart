import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/models/seerr/seerr_item_models.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/seerr/seerr_details_provider.dart';
import 'package:fladder/providers/seerr/seerr_request_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_search_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_http_transport.dart';
import 'package:fladder/seerr/seerr_json_converter.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/fladder_config.dart';
import 'package:fladder/util/seerr_helpers.dart';
import 'package:chopper/chopper.dart' as chopper;

class _TestUserNotifier extends User {
  _TestUserNotifier(this._initial);

  final AccountModel? _initial;

  @override
  AccountModel? build() => _initial;

  void setAccount(AccountModel? account) {
    state = account;
  }
}

AccountModel _makeAccount({
  required String id,
  required SeerrCredentialsModel? seerrCredentials,
  String jellyfinUrl = 'https://jellyfin.example.com',
}) {
  return AccountModel(
    name: 'User $id',
    id: id,
    avatar: '',
    lastUsed: DateTime(2026, 1, 1),
    credentials: CredentialsModel(
      token: 'jf-token-$id',
      serverId: 'srv-1',
      url: jellyfinUrl,
      serverName: 'Jellyfin',
      deviceId: 'dev-1',
    ),
    seerrCredentials: seerrCredentials,
  );
}

void main() {
  tearDown(() {
    FladderConfig.seerrBaseUrl = null;
  });

  group('SeerrHelpers security, headers, URL validation, status & anime', () {
    test('buildApiUri validates http/https scheme, strips query/fragment, and preserves subpath', () {
      final uri = SeerrHelpers.buildApiUri(
        'https://media.example.com/seerr/?ignored=1#frag',
        '/api/v1/status',
        <String, String>{'a': '1'},
      );
      expect(uri.toString(), 'https://media.example.com/seerr/api/v1/status?a=1');

      expect(() => SeerrHelpers.buildApiUri('javascript:alert(1)', '/api/v1/status'), throwsFormatException);
      expect(() => SeerrHelpers.buildApiUri('file:///etc/passwd', '/api/v1/status'), throwsFormatException);
      expect(() => SeerrHelpers.buildApiUri('seerr.local:5055', '/api/v1/status'), throwsFormatException);
      expect(() => SeerrHelpers.buildApiUri('https://', '/api/v1/status'), throwsFormatException);
    });

    test('buildRequestHeaders enforces global -> custom -> extra -> auth precedence & blocks CRLF', () {
      const creds = SeerrCredentialsModel(
        serverUrl: 'https://seerr.example.com',
        apiKey: 'real-api-key',
        customHeaders: <String, String>{
          'x-api-key': 'spoofed-key',
          'X-Shared': 'from-seerr-custom',
          'Bad\r\nHeader': 'bad',
          'X-Crlf-Value': 'ok\r\nInjected: yes',
        },
      );

      final headers = SeerrHelpers.buildRequestHeaders(
        credentials: creds,
        globalHeaders: <String, String>{
          'Cookie': 'jf-proxy=1',
          'X-Api-Key': 'global-key',
          'X-Shared': 'from-global',
          'X-Global-Only': 'global-val',
        },
        extraHeaders: <String, String>{
          'X-Extra': 'extra-val',
        },
        includeAuth: true,
        hasBody: true,
      );

      // Auth header wins case-insensitively with no duplicate keys.
      expect(headers['X-Api-Key'], 'real-api-key');
      expect(headers.keys.where((k) => k.toLowerCase() == 'x-api-key'), hasLength(1));
      // Seerr custom overrides global, extra is preserved, global non-conflicting preserved.
      expect(headers['X-Shared'], 'from-seerr-custom');
      expect(headers['X-Global-Only'], 'global-val');
      expect(headers['X-Extra'], 'extra-val');
      // CRLF / invalid headers dropped.
      expect(headers.containsKey('Bad\r\nHeader'), isFalse);
      expect(headers.containsKey('X-Crlf-Value'), isFalse);

      // Login requests (includeAuth: false) strip X-Api-Key and Cookie while keeping custom/extra headers.
      final loginHeaders = SeerrHelpers.buildRequestHeaders(
        credentials: creds,
        globalHeaders: <String, String>{'Cookie': 'stale=1'},
        extraHeaders: <String, String>{'CF-Access-Client-Id': 'cf-123'},
        includeAuth: false,
        hasBody: true,
      );
      expect(loginHeaders.keys.any((k) => k.toLowerCase() == 'x-api-key'), isFalse);
      expect(loginHeaders.keys.any((k) => k.toLowerCase() == 'cookie'), isFalse);
      expect(loginHeaders['CF-Access-Client-Id'], 'cf-123');
    });

    test('resolveServerUrl avoids double slashes', () {
      expect(
        resolveServerUrl(path: '/avatarproxy/a.png', serverUrl: 'https://seerr.example.com/'),
        'https://seerr.example.com/avatarproxy/a.png',
      );
      expect(
        resolveServerUrl(path: 'avatarproxy/a.png', serverUrl: 'https://seerr.example.com///'),
        'https://seerr.example.com/avatarproxy/a.png',
      );
    });

    test('buildSeasonStatusMap respects precedence and separates 4K from standard requests', () {
      final details = SeerrTvDetails(
        id: 100,
        seasons: [
          SeerrSeason(seasonNumber: 1),
          SeerrSeason(seasonNumber: 2),
          SeerrSeason(seasonNumber: 3),
        ],
        mediaInfo: SeerrMediaInfo(
          seasons: const [
            SeerrMediaInfoSeason(seasonNumber: 1, status: 4), // partiallyAvailable
            SeerrMediaInfoSeason(seasonNumber: 2, status: 3), // processing
          ],
          requests: [
            // Pending standard request should NOT downgrade season 1 (partiallyAvailable) or season 2 (processing).
            SeerrMediaRequest(id: 1, status: 1, is4k: false, seasons: [1, 2]),
            // 4K pending request for season 3 should NOT leak into standard season statuses.
            SeerrMediaRequest(id: 2, status: 1, is4k: true, seasons: [3]),
          ],
        ),
      );

      final stdMap = SeerrHelpers.buildSeasonStatusMap(details, is4k: false);
      expect(stdMap[1], SeerrMediaStatus.partiallyAvailable);
      expect(stdMap[2], SeerrMediaStatus.processing);
      expect(stdMap.containsKey(3), isFalse);

      final fourKMap = SeerrHelpers.buildSeasonStatusMap(details, is4k: true);
      expect(fourKMap[3], SeerrMediaStatus.pending);
    });

    test('isAnime does not misclassify Western Animation shows as anime', () {
      final simpsons = SeerrTvDetails(
        id: 456,
        genres: [SeerrGenre(id: 16, name: 'Animation'), SeerrGenre(id: 35, name: 'Comedy')],
        keywords: [SeerrKeyword(id: 100, name: 'cartoon')],
      );
      expect(SeerrHelpers.isAnime(simpsons), isFalse);

      final animeByKeywordId = SeerrTvDetails(
        id: 1429,
        genres: [SeerrGenre(id: 16, name: 'Animation')],
        keywords: [SeerrKeyword(id: 210024, name: 'anime')],
      );
      expect(SeerrHelpers.isAnime(animeByKeywordId), isTrue);
    });
  });

  group('Seerr models, permissions, quota & JSON converter hardening', () {
    test('canManageRequests vs canRequestAdvanced and 4K/autoApprove permissions', () {
      final advancedOnly = SeerrUserModel(id: 1, permissions: SeerrPermission.requestAdvanced.bit);
      expect(advancedOnly.canManageRequests, isFalse);
      expect(advancedOnly.canRequestAdvanced, isTrue);

      final manager = SeerrUserModel(id: 2, permissions: SeerrPermission.manageRequests.bit);
      expect(manager.canManageRequests, isTrue);
      expect(manager.canRequestAdvanced, isTrue);

      final fourKOnly = SeerrUserModel(
        id: 3,
        permissions: SeerrPermission.request4kMovie.bit | SeerrPermission.autoApprove4kMovie.bit,
      );
      expect(fourKOnly.canRequestStandard(isTv: false), isFalse);
      expect(fourKOnly.canRequest4k(isTv: false), isTrue);
      expect(fourKOnly.canRequestMedia(isTv: false), isTrue);
      expect(fourKOnly.canAutoApprove(isTv: false, is4k: false), isFalse);
      expect(fourKOnly.canAutoApprove(isTv: false, is4k: true), isTrue);
    });

    test('SeerrQuotaEntry.hasRestrictions handles null and 0 limits as unlimited', () {
      expect(SeerrQuotaEntry(limit: null, restricted: false).hasRestrictions, isFalse);
      expect(SeerrQuotaEntry(limit: 0, remaining: 0, restricted: false).hasRestrictions, isFalse);
      expect(SeerrQuotaEntry(limit: 5, remaining: 2, restricted: false).hasRestrictions, isTrue);
      expect(SeerrQuotaEntry(limit: null, restricted: true).hasRestrictions, isTrue);
    });

    test('model parsing resists DB row id fallback, empty jellyfinMediaId, unknown mediaType, and unclamped progress', () {
      final req = SeerrMediaRequest.fromJson(<String, dynamic>{
        'id': 10,
        'status': 1,
        'seasons': [
          <String, dynamic>{'id': 999}, // DB row ID only, no seasonNumber -> ignored
          <String, dynamic>{'id': 1000, 'seasonNumber': 2},
        ],
      });
      expect(req.seasons, [2]);

      final mediaInfo = SeerrMediaInfo(jellyfinMediaId4k: '', jellyfinMediaId: 'jf-std-1');
      expect(mediaInfo.primaryJellyfinMediaId, 'jf-std-1');

      final credit = SeerrPersonCredit.fromJson(<String, dynamic>{
        'id': 7,
        'mediaType': 'unexpected_future_type',
        'title': 'Future Item',
      });
      expect(credit.mediaType, isNull);

      expect(SeerrDownloadStatus(size: 0, sizeLeft: 0).progressPercentage, isNull);
      expect(SeerrDownloadStatus(size: 100, sizeLeft: 150).progressPercentage, 0.0);
      expect(SeerrDownloadStatus(size: 100, sizeLeft: -50).progressPercentage, 100.0);
    });

    test('SeerrJsonConverter handles empty typed body and marks malformed JSON/HTML as unsuccessful', () async {
      const converter = SeerrJsonConverter();

      final emptyResp = chopper.Response<dynamic>(http.Response('', 204), '');
      final convertedEmpty = await converter.convertResponse<SeerrStatus, SeerrStatus>(emptyResp);
      expect(convertedEmpty.body, isNull);

      final htmlResp = chopper.Response<dynamic>(
        http.Response('<!DOCTYPE html><html><body>Login</body></html>', 200),
        '<!DOCTYPE html><html><body>Login</body></html>',
      );
      final convertedHtml = await converter.convertResponse<SeerrStatus, SeerrStatus>(htmlResp);
      expect(convertedHtml.isSuccessful, isFalse);
      expect(convertedHtml.body, isNull);
    });
  });

  group('SeerrHttpTransport resilience & cache invalidation', () {
    test('rejects HTML 200 proxy login pages and malformed JSON, enforces timeout, and supports empty 204', () async {
      final mockClient = MockClient((http.Request req) async {
        if (req.url.path.endsWith('/html')) {
          return http.Response(
            '<!DOCTYPE html><html><body>SSO Login</body></html>',
            200,
            headers: {'content-type': 'text/html; charset=utf-8'},
          );
        }
        if (req.url.path.endsWith('/badjson')) {
          return http.Response('{not valid json', 200);
        }
        if (req.url.path.endsWith('/empty204')) {
          return http.Response('', 204);
        }
        if (req.url.path.endsWith('/slow')) {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return http.Response('{}', 200);
        }
        return http.Response('{"message":"Denied"}', 403);
      });

      final transport = SeerrHttpTransport(
        readCredentials: () => const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
        client: mockClient,
        requestTimeout: const Duration(milliseconds: 40),
      );

      await expectLater(transport.sendJson('GET', '/api/v1/html'), throwsA(isA<SeerrApiException>()));
      final htmlChopper = await transport.sendChopperResponse<SeerrStatus>(
        'GET',
        '/api/v1/html',
        decode: (d) => SeerrStatus.fromJson(d as Map<String, dynamic>),
      );
      expect(htmlChopper.isSuccessful, isFalse);

      await expectLater(transport.sendJson('GET', '/api/v1/badjson'), throwsA(isA<SeerrApiException>()));

      final deleteResp = await transport.sendChopperResponse<dynamic>(
        'DELETE',
        '/api/v1/empty204',
        allowEmptyBody: true,
      );
      expect(deleteResp.isSuccessful, isTrue);

      await expectLater(transport.sendJson('GET', '/api/v1/slow'), throwsA(isA<SeerrApiException>()));
      transport.dispose();
    });
  });

  group('Seerr providers: account switch, auth headers, details, requests, pagination & search', () {
    test('account switch resets SeerrUser even when preset baseUrl + browser cookie are identical', () async {
      FladderConfig.seerrBaseUrl = 'https://shared-seerr.example.com';
      var meCallCount = 0;
      final firstUserCompleter = Completer<http.Response>();

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/v1/auth/me') {
          meCallCount++;
          if (meCallCount == 1) {
            return firstUserCompleter.future;
          }
          return http.Response(jsonEncode({'id': 202, 'displayName': 'Account B', 'permissions': 32}), 200);
        }
        return http.Response('{}', 200);
      });

      const sharedCreds = SeerrCredentialsModel(
        serverUrl: '',
        sessionCookie: seerrBrowserManagedCookie,
      );
      final userNotifier = _TestUserNotifier(_makeAccount(id: 'acct-A', seerrCredentials: sharedCreds));

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(() => userNotifier),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            ref.watch(userProvider.select((u) => (u?.id, u?.seerrCredentials)));
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      // Subscribe so providers stay alive across account switch.
      final sub = container.listen(seerrUserProvider, (_, _) {});
      addTearDown(sub.close);

      await Future<void>.delayed(Duration.zero);
      expect(meCallCount, 1);

      // Switch from Account A to Account B BEFORE Account A's /auth/me completes.
      userNotifier.setAccount(_makeAccount(id: 'acct-B', seerrCredentials: sharedCreds));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Complete stale Account A response (with Admin permission!) AFTER switch.
      firstUserCompleter.complete(
        http.Response(jsonEncode({'id': 101, 'displayName': 'Admin A', 'permissions': 2}), 200),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final currentSeerrUser = container.read(seerrUserProvider);
      expect(currentSeerrUser?.id, 202);
      expect(currentSeerrUser?.isAdmin, isFalse);
    });

    test('authenticateLocal/authenticateJellyfin forward custom headers, strip stale auth, and retry with Jellyfin host',
        () async {
      final recorded = <http.Request>[];
      var jellyfinAttempts = 0;

      final mockClient = MockClient((http.Request req) async {
        recorded.add(req);
        if (req.url.path == '/api/v1/auth/local') {
          return http.Response(
            jsonEncode({'id': 1, 'displayName': 'Local'}),
            200,
            headers: {'set-cookie': 'connect.sid=local_cookie; Path=/; HttpOnly'},
          );
        }
        if (req.url.path == '/api/v1/auth/jellyfin') {
          jellyfinAttempts++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (jellyfinAttempts == 1) {
            expect(body.containsKey('hostname'), isFalse);
            return http.Response(jsonEncode({'message': 'Hostname is required'}), 400);
          }
          expect(body['hostname'], 'jf.internal.example');
          return http.Response(
            jsonEncode({'id': 2, 'displayName': 'JF'}),
            200,
            headers: {'set-cookie': 'connect.sid=jf_cookie; Path=/; HttpOnly'},
          );
        }
        return http.Response('{}', 404);
      });

      final userNotifier = _TestUserNotifier(
        _makeAccount(
          id: 'acct-1',
          jellyfinUrl: 'https://jf.internal.example:8920/jellyfin',
          seerrCredentials: const SeerrCredentialsModel(
            serverUrl: 'https://seerr.example.com',
            apiKey: 'stale-api-key',
          ),
        ),
      );

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(() => userNotifier),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final service = container.read(seerrApiProvider);
      final localCookie = await service.authenticateLocal(
        email: 'a@b.com',
        password: 'pw',
        headers: const {'CF-Access-Client-Id': 'cf-id'},
      );
      expect(localCookie, 'connect.sid=local_cookie');
      expect(recorded.first.headers['CF-Access-Client-Id'], 'cf-id');
      expect(recorded.first.headers.containsKey('X-Api-Key'), isFalse);

      final jfCookie = await service.authenticateJellyfin(
        username: 'alice',
        password: 'pw',
        headers: const {'X-Proxy': 'ok'},
      );
      expect(jfCookie, 'connect.sid=jf_cookie');
      expect(jellyfinAttempts, 2);
      expect(recorded.last.headers['X-Proxy'], 'ok');
      expect(recorded.last.headers.containsKey('X-Api-Key'), isFalse);
    });

    test('SeerrDetails fetches /tv once, preserves seasonStatuses, survives ratings failure, and calls /decline',
        () async {
      var tvDetailsCalls = 0;
      String? declineMethod;
      String? declinePath;

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/v1/auth/me') {
          return http.Response(jsonEncode({'id': 7, 'displayName': 'Mgr', 'permissions': 16 | 32}), 200);
        }
        if (req.url.path == '/api/v1/tv/1396') {
          tvDetailsCalls++;
          return http.Response(
            jsonEncode({
              'id': 1396,
              'name': 'Breaking Bad',
              'firstAirDate': '2008-01-20',
              'seasons': [
                {'seasonNumber': 1, 'episodeCount': 7},
                {'seasonNumber': 2, 'episodeCount': 13},
              ],
              'mediaInfo': {
                'id': 55,
                'tmdbId': 1396,
                'status': 4,
                'seasons': [
                  {'seasonNumber': 1, 'status': 5},
                ],
                'requests': [
                  {'id': 88, 'status': 1, 'is4k': false, 'seasons': [2]},
                ],
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/tv/1396/ratings') {
          return http.Response('Internal Server Error', 500);
        }
        if (req.url.path.endsWith('/recommendations') || req.url.path.endsWith('/similar')) {
          return http.Response(jsonEncode({'results': []}), 200);
        }
        if (req.url.path == '/api/v1/request/88/decline') {
          declineMethod = req.method;
          declinePath = req.url.path;
          return http.Response(jsonEncode({'id': 88, 'status': 3}), 200);
        }
        return http.Response('{}', 404);
      });

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(
            () => _TestUserNotifier(
              _makeAccount(
                id: 'u1',
                seerrCredentials: const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
              ),
            ),
          ),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final provider = seerrDetailsProvider(tmdbId: 1396, mediaType: SeerrMediaType.tvshow);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      final state = container.read(provider);
      expect(tvDetailsCalls, 1);
      expect(state.currentUser?.id, 7);
      expect(state.seasonStatuses[1], SeerrMediaStatus.available);
      expect(state.seasonStatuses[2], SeerrMediaStatus.pending);
      expect(state.poster?.seasonStatuses?[2], SeerrMediaStatus.pending);

      await container.read(provider.notifier).declineRequest(88);
      expect(declineMethod, 'POST');
      expect(declinePath, '/api/v1/request/88/decline');
    });

    test('SeerrDetails does not throw UnmountedRefException when disposed before build microtask drains', () async {
      final uncaughtErrors = <Object>[];

      await runZonedGuarded(() async {
        final mockClient = MockClient((http.Request req) async {
          return http.Response('{}', 200);
        });

        final container = ProviderContainer(
          overrides: [
            userProvider.overrideWith(
              () => _TestUserNotifier(
                _makeAccount(
                  id: 'u1',
                  seerrCredentials: const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
                ),
              ),
            ),
            offlineStateProvider.overrideWithValue(false),
            seerrTransportProvider.overrideWith((ref) {
              return SeerrHttpTransport(
                readCredentials: () => ref.read(userProvider)?.seerrCredentials,
                client: mockClient,
              );
            }),
          ],
        );

        final provider = seerrDetailsProvider(tmdbId: 550, mediaType: SeerrMediaType.movie);
        final notifier = container.read(provider.notifier);
        // Dispose immediately BEFORE the build() microtask executes fetch().
        container.dispose();
        // Also invoke fetch() directly after dispose to verify direct guard.
        await notifier.fetch();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }, (error, stackTrace) {
        uncaughtErrors.add(error);
      });

      expect(uncaughtErrors, isEmpty);
    });

    test('SeerrRequest handles 4K defaults, tag reset on server switch, unlimited 0 quota, and non-advanced payload',
        () async {
      Map<String, dynamic>? submittedPayload;

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/v1/auth/me') {
          return http.Response(
            jsonEncode({
              'id': 11,
              'displayName': 'Viewer',
              // request + request4k + requestAdvanced (NOT manageRequests)
              'permissions': SeerrPermission.request.bit |
                  SeerrPermission.request4k.bit |
                  SeerrPermission.requestAdvanced.bit,
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/movie/550') {
          return http.Response(
            jsonEncode({
              'id': 550,
              'title': 'Fight Club',
              'mediaInfo': {
                'id': 12,
                'tmdbId': 550,
                'status': 5,
                'requests': [
                  {
                    'id': 1,
                    'status': 2, // approved standard request by same user
                    'is4k': false,
                    'requestedBy': {'id': 11},
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/user/11/quota') {
          return http.Response(
            jsonEncode({
              'movie': {'limit': 0, 'used': 0, 'remaining': 0, 'restricted': false},
              'tv': {'limit': null, 'used': 0, 'remaining': null, 'restricted': false},
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/service/radarr') {
          // Intentionally put 4K default server FIRST to test defaultRadarr filtering.
          return http.Response(
            jsonEncode([
              {'id': 2, 'name': 'Radarr 4K', 'is4k': true, 'isDefault': true},
              {'id': 1, 'name': 'Radarr HD', 'is4k': false, 'isDefault': true},
            ]),
            200,
          );
        }
        if (req.url.path == '/api/v1/service/radarr/1') {
          return http.Response(
            jsonEncode({
              'server': {
                'id': 1,
                'name': 'Radarr HD',
                'is4k': false,
                'isDefault': true,
                'activeProfileId': 999, // stale profile ID -> must fallback to first profile
                'activeDirectory': '/movies',
                'activeTags': [10],
              },
              'profiles': [
                {'id': 1, 'name': 'HD-1080p'},
              ],
              'rootFolders': [
                {'id': 1, 'path': '/movies'},
              ],
              'tags': [
                {'id': 10, 'label': 'hd-tag'},
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/service/radarr/2') {
          return http.Response(
            jsonEncode({
              'server': {
                'id': 2,
                'name': 'Radarr 4K',
                'is4k': true,
                'isDefault': true,
                'activeProfileId': 2,
                'activeDirectory': '/movies-4k',
                'activeTags': [20],
              },
              'profiles': [
                {'id': 2, 'name': 'Ultra-HD'},
              ],
              'rootFolders': [
                {'id': 2, 'path': '/movies-4k'},
              ],
              'tags': [
                {'id': 20, 'label': '4k-tag'},
              ],
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/request' && req.method == 'POST') {
          submittedPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response(jsonEncode({'id': 99, 'status': 1, 'is4k': true}), 201);
        }
        return http.Response('{}', 404);
      });

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(
            () => _TestUserNotifier(
              _makeAccount(
                id: 'u1',
                seerrCredentials: const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
              ),
            ),
          ),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(seerrRequestProvider, (_, _) {});
      addTearDown(sub.close);

      final poster = SeerrDashboardPosterModel(
        id: 'tmdb:movie:550',
        type: SeerrMediaType.movie,
        tmdbId: 550,
        jellyfinItemId: null,
        title: 'Fight Club',
        overview: '',
        images: ImagesData(),
        mediaStatus: SeerrMediaStatus.available,
      );

      final notifier = container.read(seerrRequestProvider.notifier);
      await notifier.initialize(poster);

      final hdState = container.read(seerrRequestProvider);
      // Picks non-4K default even though 4K server came first!
      expect(hdState.selectedRadarrServer?.id, 1);
      expect(hdState.use4k, isFalse);
      // Stale activeProfileId falls back to profiles.first.
      expect(hdState.selectedProfile?.id, 1);
      // Initialized activeTags from HD server.
      expect(hdState.selectedTags.map((t) => t.id), [10]);
      // limit == 0, remaining == 0, restricted == false is NOT quota-restricted.
      expect(hdState.isQuotaRestricted, isFalse);
      // Already has standard approved request by user 11 -> cannot submit another HD request.
      expect(hdState.canSubmitRequest, isFalse);

      // Toggle 4K -> switches to 4K server, resets tags to 4K server's activeTags, and unlocks submit!
      notifier.toggle4k(true);
      final fourKState = container.read(seerrRequestProvider);
      expect(fourKState.selectedRadarrServer?.id, 2);
      expect(fourKState.selectedTags.map((t) => t.id), [20]);
      expect(fourKState.canSubmitRequest, isTrue);

      final result = await notifier.submitRequest();
      expect(result?.isSuccess, isTrue);
      expect(submittedPayload?['is4k'], isTrue);
      expect(submittedPayload?['serverId'], 2);
      expect(submittedPayload?['tags'], [20]);
    });

    test('SeerrIssuesNotifier deduplicates pagination, decrements skip on delete, and cancels stale filter races',
        () async {
      final recordedSkips = <int>[];
      final openSlowCompleter = Completer<http.Response>();

      final mockClient = MockClient((http.Request req) async {
        if (req.url.path == '/api/v1/issue' && req.method == 'GET') {
          final filter = req.url.queryParameters['filter'];
          final skip = int.parse(req.url.queryParameters['skip'] ?? '0');
          recordedSkips.add(skip);

          if (filter == 'open' && skip == 0 && recordedSkips.length == 1) {
            return http.Response(
              jsonEncode({
                'pageInfo': {'results': 3},
                'results': [
                  {'id': 1, 'issueType': 1, 'status': 1, 'media': {'id': 10, 'tmdbId': 500, 'mediaType': 'movie'}},
                  {'id': 2, 'issueType': 2, 'status': 1, 'media': {'id': 11, 'tmdbId': 500, 'mediaType': 'tv'}},
                ],
              }),
              200,
            );
          }
          if (filter == 'open' && skip == 1) {
            // Overlap id:2 to verify deduplication + new id:3 at adjusted skip=1!
            return http.Response(
              jsonEncode({
                'pageInfo': {'results': 2},
                'results': [
                  {'id': 2, 'issueType': 2, 'status': 1, 'media': {'id': 11, 'tmdbId': 500, 'mediaType': 'tv'}},
                  {'id': 3, 'issueType': 3, 'status': 1, 'media': {'id': 12, 'tmdbId': 501, 'mediaType': 'tv'}},
                ],
              }),
              200,
            );
          }
          if (filter == 'all') {
            return openSlowCompleter.future;
          }
          if (filter == 'resolved') {
            return http.Response(
              jsonEncode({
                'pageInfo': {'results': 1},
                'results': [
                  {'id': 99, 'issueType': 1, 'status': 2},
                ],
              }),
              200,
            );
          }
        }
        if (req.url.path == '/api/v1/issue/1' && req.method == 'DELETE') {
          return http.Response('', 204);
        }
        return http.Response(jsonEncode({'total': 0, 'open': 0, 'closed': 0}), 200);
      });

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(
            () => _TestUserNotifier(
              _makeAccount(
                id: 'u1',
                seerrCredentials: const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
              ),
            ),
          ),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      const scope = SeerrIssuesScope(tmdbId: 500, mediaType: SeerrMediaType.tvshow);
      final provider = seerrIssuesStateProvider(scope);
      final sub = container.listen(provider, (_, _) {});
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 30));

      final notifier = container.read(provider.notifier);
      // Scope with mediaType=tvshow excludes the movie with identical tmdbId=500.
      expect(notifier.filteredIssues().map((i) => i.id), [2]);
      expect(container.read(provider).currentSkip, 2);

      // Delete issue #1 -> currentSkip decrements from 2 to 1.
      await notifier.deleteIssue(1);
      expect(container.read(provider).currentSkip, 1);

      // loadMore queries skip=1 and deduplicates overlapping issue #2 while adding #3.
      await notifier.loadMore();
      expect(recordedSkips.last, 1);
      expect(container.read(provider).issues.map((i) => i.id), [2, 3]);

      // Start slow 'all' filter, immediately switch to 'resolved' -> stale 'all' response must be discarded!
      final slowFuture = notifier.setFilter(SeerrIssueFilter.all);
      await notifier.setFilter(SeerrIssueFilter.resolved);
      openSlowCompleter.complete(
        http.Response(
          jsonEncode({
            'pageInfo': {'results': 1},
            'results': [
              {'id': 777, 'issueType': 1, 'status': 1},
            ],
          }),
          200,
        ),
      );
      await slowFuture;

      expect(container.read(provider).filter, SeerrIssueFilter.resolved);
      expect(container.read(provider).issues.map((i) => i.id), [99]);
    });

    test('SeerrSearch.initializeAndSubmit runs sequentially, uses watchRegion certifications, and deduplicates pages',
        () async {
      final requestedPaths = <Uri>[];

      final mockClient = MockClient((http.Request req) async {
        requestedPaths.add(req.url);
        if (req.url.path == '/api/v1/watchproviders/regions') {
          return http.Response(
            jsonEncode([
              {'iso_3166_1': 'GB', 'english_name': 'United Kingdom'},
              {'iso_3166_1': 'US', 'english_name': 'United States'},
            ]),
            200,
          );
        }
        if (req.url.path == '/api/v1/genres/movie') {
          return http.Response(jsonEncode([{'id': 28, 'name': 'Action'}]), 200);
        }
        if (req.url.path == '/api/v1/watchproviders/movies') {
          return http.Response(jsonEncode([{'id': 8, 'name': 'Netflix'}]), 200);
        }
        if (req.url.path == '/api/v1/certifications/movie') {
          return http.Response(
            jsonEncode({
              'certifications': {
                'US': [
                  {'certification': 'PG-13', 'order': 1},
                ],
                'GB': [
                  {'certification': '12A', 'order': 1},
                ],
              },
            }),
            200,
          );
        }
        if (req.url.path == '/api/v1/discover/movies') {
          final page = int.parse(req.url.queryParameters['page'] ?? '1');
          if (page == 1) {
            return http.Response(
              jsonEncode({
                'page': 1,
                'totalPages': 2,
                'results': [
                  {'id': 1, 'mediaType': 'movie', 'title': 'Movie One'},
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'page': 2,
              'totalPages': 2,
              'results': [
                {'id': 1, 'mediaType': 'movie', 'title': 'Movie One'}, // duplicate across page boundary
                {'id': 2, 'mediaType': 'movie', 'title': 'Movie Two'},
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(
            () => _TestUserNotifier(
              _makeAccount(
                id: 'u1',
                seerrCredentials: const SeerrCredentialsModel(serverUrl: 'https://seerr.example.com', apiKey: 'k'),
              ),
            ),
          ),
          offlineStateProvider.overrideWithValue(false),
          seerrTransportProvider.overrideWith((ref) {
            return SeerrHttpTransport(
              readCredentials: () => ref.read(userProvider)?.seerrCredentials,
              client: mockClient,
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final sub = container.listen(seerrSearchProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(seerrSearchProvider.notifier);
      await notifier.initializeAndSubmit(mode: SeerrSearchMode.discoverMovies, yearGte: 2026);

      final state = container.read(seerrSearchProvider);
      expect(state.searchMode, SeerrSearchMode.discoverMovies);
      expect(state.results.map((r) => r.tmdbId), [1]);
      final discoverUri = requestedPaths.firstWhere((u) => u.path == '/api/v1/discover/movies');
      expect(discoverUri.queryParameters['primaryReleaseDateGte'], '2026-01-01');

      // Switch watch region to GB -> certifications update from US ('PG-13') to GB ('12A').
      await notifier.setWatchRegionWithoutSubmit('GB');
      expect(container.read(seerrSearchProvider).filters.certifications.keys.map((c) => c.certification), ['12A']);

      // loadMore deduplicates Movie One (id=1).
      await notifier.loadMore();
      expect(container.read(seerrSearchProvider).results.map((r) => r.tmdbId), [1, 2]);
    });
  });
}
