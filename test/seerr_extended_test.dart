import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/seerr/seerr_extended_api.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/fladder_config.dart';
import 'package:fladder/util/seerr_helpers.dart';

void main() {
  tearDown(() {
    FladderConfig.seerrBaseUrl = null;
  });

  group('SeerrIssue & SeerrIssuesResponse models', () {
    test('parses issue JSON with media, creator, and comments and roundtrips', () {
      final json = <String, dynamic>{
        'pageInfo': <String, dynamic>{
          'pages': 2,
          'pageSize': 20,
          'results': 25,
          'page': 1,
        },
        'results': <dynamic>[
          <String, dynamic>{
            'id': 42,
            'issueType': 2,
            'status': 1,
            'problemSeason': 3,
            'problemEpisode': 7,
            'createdAt': '2026-12-01T10:15:00.000Z',
            'updatedAt': '2026-12-02T12:30:00.000Z',
            'media': <String, dynamic>{
              'id': 99,
              'tmdbId': 1396,
              'tvdbId': 81189,
              'status': 5,
              'mediaType': 'tv',
            },
            'createdBy': <String, dynamic>{
              'id': 5,
              'displayName': 'Alice',
              'username': 'alice',
              'avatar': '/avatarproxy/alice.png',
            },
            'comments': <dynamic>[
              <String, dynamic>{
                'id': 101,
                'message': 'Audio track is out of sync after 12m.',
                'createdAt': '2026-12-01T10:15:00.000Z',
                'user': <String, dynamic>{
                  'id': 5,
                  'displayName': 'Alice',
                },
              },
            ],
          },
        ],
      };

      final response = SeerrIssuesResponse.fromJson(json);
      expect(response.pageInfo?.results, 25);
      expect(response.results, hasLength(1));

      final issue = response.results.first;
      expect(issue.id, 42);
      expect(issue.issueType, SeerrIssueType.audio);
      expect(issue.status, SeerrIssueStatus.open);
      expect(issue.isOpen, isTrue);
      expect(issue.isResolved, isFalse);
      expect(issue.episodeScopeLabel, 'S3E7');
      expect(issue.media?.tmdbId, 1396);
      expect(issue.createdBy?.displayName, 'Alice');
      expect(issue.comments, hasLength(1));
      expect(issue.comments.first.message, 'Audio track is out of sync after 12m.');

      final roundtrip = SeerrIssuesResponse.fromJson(response.toJson());
      expect(roundtrip.results.first.id, 42);
      expect(roundtrip.results.first.issueType, SeerrIssueType.audio);
      expect(roundtrip.results.first.comments.first.id, 101);
    });

    test('formats episodeScopeLabel for series, season, and episode scopes', () {
      const wholeSeries = SeerrIssue(id: 1, issueType: SeerrIssueType.video, status: SeerrIssueStatus.open);
      const seasonOnly = SeerrIssue(
        id: 2,
        issueType: SeerrIssueType.subtitle,
        status: SeerrIssueStatus.open,
        problemSeason: 2,
      );
      const episodeOnly = SeerrIssue(
        id: 3,
        issueType: SeerrIssueType.other,
        status: SeerrIssueStatus.resolved,
        problemEpisode: 4,
      );

      expect(wholeSeries.episodeScopeLabel, isNull);
      expect(seasonOnly.episodeScopeLabel, 'Season 2');
      expect(episodeOnly.episodeScopeLabel, 'Episode 4');
      expect(episodeOnly.isResolved, isTrue);
    });
  });

  group('SeerrIssueCount & SeerrRequestCount models', () {
    test('parses counts with defaults for missing fields', () {
      final issueCount = SeerrIssueCount.fromJson(<String, dynamic>{
        'total': 7,
        'video': 2,
        'audio': 3,
        'open': 4,
        'closed': 3,
      });
      expect(issueCount.total, 7);
      expect(issueCount.video, 2);
      expect(issueCount.audio, 3);
      expect(issueCount.subtitles, 0);
      expect(issueCount.open, 4);
      expect(issueCount.closed, 3);

      final reqCount = SeerrRequestCount.fromJson(<String, dynamic>{
        'total': 18,
        'pending': 3,
        'approved': 5,
        'processing': 2,
        'available': 8,
      });
      expect(reqCount.total, 18);
      expect(reqCount.pending, 3);
      expect(reqCount.approved, 5);
      expect(reqCount.declined, 0);
      expect(reqCount.available, 8);
    });
  });

  group('SeerrWatchlistResponse & SeerrWatchlistItem', () {
    test('parses camelCase and snake_case watchlist items and converts to poster model', () {
      final parsed = SeerrWatchlistResponse.fromJson(<String, dynamic>{
        'page': 1,
        'totalPages': 1,
        'totalResults': 2,
        'results': <dynamic>[
          <String, dynamic>{
            'tmdbId': 550,
            'mediaType': 'movie',
            'title': 'Fight Club',
            'posterPath': '/poster1.jpg',
            'backdropPath': '/backdrop1.jpg',
            'releaseDate': '1999-10-15',
            'overview': 'Overview text',
            'mediaInfo': <String, dynamic>{
              'id': 12,
              'tmdbId': 550,
              'status': 5,
              'jellyfinMediaId': 'jf-550',
            },
          },
          <String, dynamic>{
            'id': 1399,
            'name': 'Game of Thrones',
            'poster_path': '/got.jpg',
            'first_air_date': '2011-04-17',
          },
          <String, dynamic>{
            'title': 'Invalid zero id should be ignored',
          },
        ],
      });

      expect(parsed.results, hasLength(2));

      final moviePoster = parsed.results.first.toPosterModel();
      expect(moviePoster.type, SeerrMediaType.movie);
      expect(moviePoster.tmdbId, 550);
      expect(moviePoster.title, 'Fight Club');
      expect(moviePoster.releaseYear, '1999');
      expect(moviePoster.jellyfinItemId, 'jf-550');
      expect(moviePoster.mediaStatus, SeerrMediaStatus.available);
      expect(moviePoster.images.primary?.path, 'https://image.tmdb.org/t/p/w500/poster1.jpg');

      final tvPoster = parsed.results[1].toPosterModel();
      expect(tvPoster.type, SeerrMediaType.tvshow);
      expect(tvPoster.tmdbId, 1399);
      expect(tvPoster.title, 'Game of Thrones');
      expect(tvPoster.releaseYear, '2011');
      expect(tvPoster.images.primary?.path, 'https://image.tmdb.org/t/p/w500/got.jpg');
    });
  });

  group('SeerrHelpers URL, auth, and cookie helpers', () {
    test('effectiveServerUrl and buildWebUrl handle trailing slashes and FladderConfig', () {
      const creds = SeerrCredentialsModel(
        serverUrl: 'https://seerr.example.com///',
        apiKey: 'secret-key',
      );
      expect(SeerrHelpers.effectiveServerUrl(creds), 'https://seerr.example.com');
      expect(SeerrHelpers.isConfigured(creds), isTrue);
      expect(SeerrHelpers.buildWebUrl(creds, '/movie/550'), 'https://seerr.example.com/movie/550');
      expect(SeerrHelpers.buildWebUrl(creds, 'tv/1396'), 'https://seerr.example.com/tv/1396');

      FladderConfig.seerrBaseUrl = 'https://override.example.com/seerr/';
      expect(SeerrHelpers.effectiveServerUrl(creds), 'https://override.example.com/seerr');
      expect(SeerrHelpers.buildWebUrl(creds, 'movie/550'), 'https://override.example.com/seerr/movie/550');
    });

    test('buildApiUri preserves base path prefixes and query params', () {
      final uri = SeerrHelpers.buildApiUri(
        'https://example.com/seerr/',
        '/api/v1/issue',
        <String, String>{'filter': 'open', 'take': '20'},
      );
      expect(uri.toString(), 'https://example.com/seerr/api/v1/issue?filter=open&take=20');
    });

    test('extractSessionCookie parses single and multi-cookie headers with Expires commas', () {
      expect(
        SeerrHelpers.extractSessionCookie('connect.sid=s%3Aabc123; Path=/; HttpOnly; SameSite=Lax'),
        'connect.sid=s%3Aabc123',
      );
      expect(
        SeerrHelpers.extractSessionCookie(
          '__cf_bm=proxy_token; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/, '
          'connect.sid=s%3Asession_id; Path=/; HttpOnly',
        ),
        '__cf_bm=proxy_token; connect.sid=s%3Asession_id',
      );
      expect(SeerrHelpers.extractSessionCookie('  '), isNull);
      expect(SeerrHelpers.extractSessionCookie('Path=/; HttpOnly'), isNull);
    });

    test('buildAuthHeaders handles API key, cookie, browser-managed cookie, and custom headers', () {
      const apiKeyCreds = SeerrCredentialsModel(
        serverUrl: 'https://seerr.local',
        apiKey: 'my-key',
        sessionCookie: 'connect.sid=ignored',
        customHeaders: <String, String>{'CF-Access-Client-Id': 'abc'},
      );
      expect(
        SeerrHelpers.buildAuthHeaders(apiKeyCreds),
        <String, String>{'X-Api-Key': 'my-key', 'CF-Access-Client-Id': 'abc'},
      );

      const cookieCreds = SeerrCredentialsModel(
        serverUrl: 'https://seerr.local',
        sessionCookie: 'connect.sid=my-cookie',
      );
      expect(
        SeerrHelpers.buildAuthHeaders(cookieCreds),
        <String, String>{'Cookie': 'connect.sid=my-cookie'},
      );

      const webCreds = SeerrCredentialsModel(
        serverUrl: 'https://seerr.local',
        sessionCookie: seerrBrowserManagedCookie,
      );
      expect(SeerrHelpers.buildAuthHeaders(webCreds), isEmpty);
    });

    test('resolveUserAvatar converts relative Seerr avatar paths', () {
      const creds = SeerrCredentialsModel(serverUrl: 'https://seerr.example.com/', apiKey: 'k');
      const user = SeerrUserModel(id: 1, displayName: 'Bob', avatar: '/avatarproxy/bob.png');
      final resolved = SeerrHelpers.resolveUserAvatar(user, creds);
      expect(resolved?.avatar, 'https://seerr.example.com/avatarproxy/bob.png');
    });
  });

  group('SeerrExtendedApi HTTP client integration', () {
    test('sends auth/custom headers and parses issue, request, and watchlist endpoints', () async {
      final recordedRequests = <http.Request>[];
      final mockClient = MockClient((http.Request request) async {
        recordedRequests.add(request);
        final path = request.url.path;

        if (request.method == 'GET' && path == '/subpath/api/v1/issue') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'pageInfo': <String, dynamic>{'pages': 1, 'pageSize': 20, 'results': 1, 'page': 1},
              'results': <dynamic>[
                <String, dynamic>{
                  'id': 7,
                  'issueType': 1,
                  'status': 1,
                  'createdBy': <String, dynamic>{
                    'id': 2,
                    'displayName': 'Jane',
                    'avatar': '/avatarproxy/jane.png',
                  },
                },
              ],
            }),
            200,
          );
        }

        if (request.method == 'POST' && path == '/subpath/api/v1/issue') {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          expect(payload['mediaId'], 99);
          expect(payload['issueType'], 3);
          expect(payload['problemSeason'], 1);
          expect(payload['problemEpisode'], 4);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 8,
              'issueType': 3,
              'status': 1,
              'problemSeason': 1,
              'problemEpisode': 4,
            }),
            201,
          );
        }

        if (request.method == 'POST' && path == '/subpath/api/v1/issue/8/resolved') {
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 8, 'issueType': 3, 'status': 2}),
            200,
          );
        }

        if (request.method == 'POST' && path == '/subpath/api/v1/request/55/decline') {
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 55, 'status': 3}),
            200,
          );
        }

        if (request.method == 'POST' && path == '/subpath/api/v1/request/55/retry') {
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 55, 'status': 2}),
            200,
          );
        }

        if (request.method == 'GET' && path == '/subpath/api/v1/discover/watchlist') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'page': 1,
              'totalPages': 1,
              'totalResults': 1,
              'results': <dynamic>[
                <String, dynamic>{
                  'tmdbId': 603,
                  'mediaType': 'movie',
                  'title': 'The Matrix',
                  'releaseDate': '1999-03-31',
                },
              ],
            }),
            200,
          );
        }

        return http.Response(jsonEncode(<String, dynamic>{'message': 'Forbidden'}), 403);
      });

      const creds = SeerrCredentialsModel(
        serverUrl: 'https://media.example.com/subpath/',
        sessionCookie: 'connect.sid=abc',
        customHeaders: <String, String>{'X-Custom': '123'},
      );
      final api = SeerrExtendedApi(readCredentials: () => creds, client: mockClient);

      final issuesResp = await api.getIssues(filter: 'open');
      expect(issuesResp.results, hasLength(1));
      expect(
        issuesResp.results.first.createdBy?.avatar,
        'https://media.example.com/subpath/avatarproxy/jane.png',
      );
      expect(recordedRequests.first.headers['Cookie'], 'connect.sid=abc');
      expect(recordedRequests.first.headers['X-Custom'], '123');

      final created = await api.createIssue(
        mediaId: 99,
        issueType: SeerrIssueType.subtitle,
        message: 'Subtitles missing',
        problemSeason: 1,
        problemEpisode: 4,
      );
      expect(created.id, 8);

      final resolved = await api.updateIssueStatus(issueId: 8, status: SeerrIssueStatus.resolved);
      expect(resolved.status, SeerrIssueStatus.resolved);

      final declined = await api.declineRequest(55);
      expect(declined.requestStatus, SeerrRequestStatus.declined);

      final retried = await api.retryRequest(55);
      expect(retried.requestStatus, SeerrRequestStatus.approved);

      final watchlist = await api.getWatchlist();
      expect(watchlist, hasLength(1));
      expect(watchlist.first.title, 'The Matrix');

      await expectLater(
        api.deleteRequest(999),
        throwsA(
          isA<SeerrApiException>()
              .having((SeerrApiException e) => e.statusCode, 'statusCode', 403)
              .having((SeerrApiException e) => e.message, 'message', 'Forbidden'),
        ),
      );

      api.dispose();
    });
  });
}
