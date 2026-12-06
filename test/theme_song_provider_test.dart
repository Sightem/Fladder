import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart' as connectivity;
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/theme_song_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

class _OnlineConnectivity extends connectivity.ConnectivityStatus {
  @override
  connectivity.ConnectionState build() => connectivity.ConnectionState.wifi;
}

class _TestUser extends User {
  @override
  AccountModel? build() => AccountModel(
        name: 'Tester',
        id: 'user-1',
        avatar: '',
        lastUsed: DateTime(2026),
        credentials: CredentialsModel(
          token: 'secret-token',
          url: 'https://jf.example.com',
          deviceId: 'dev-1',
        ),
      );
}

class _FakeJellyService extends Fake implements JellyService {
  final Map<String, ThemeMediaResult> responses = <String, ThemeMediaResult>{};
  final List<String> requestedIds = <String>[];

  @override
  Future<chopper.Response<ThemeMediaResult>> itemsItemIdThemeSongsGet({
    required String itemId,
    bool inheritFromParent = true,
  }) async {
    requestedIds.add(itemId);
    final body = responses[itemId] ?? const ThemeMediaResult(items: <BaseItemDto>[]);
    return chopper.Response<ThemeMediaResult>(http.Response('', 200), body);
  }
}

class _FakeJellyApi extends JellyApi {
  _FakeJellyApi(this.service);

  final JellyService service;

  @override
  JellyService build() => service;
}

class _FakeThemeSongBackend implements ThemeSongBackend {
  final List<String> openedUrls = <String>[];
  final List<Map<String, String>> openedHeaders = <Map<String, String>>[];
  final List<double> volumeHistory = <double>[];
  int stopCount = 0;

  @override
  Future<void> open(
    String url, {
    required Map<String, String> headers,
    required double initialVolume,
  }) async {
    openedUrls.add(url);
    openedHeaders.add(headers);
    volumeHistory.add(initialVolume);
  }

  @override
  Future<void> setVolume(double volume) async {
    volumeHistory.add(volume);
  }

  @override
  Future<void> stopAndDispose() async {
    stopCount++;
  }
}

void main() {
  group('Theme song settings & URL builder', () {
    test('defaults to disabled and 30% volume, persisting updates', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
        ],
      );

      expect(container.read(themeSongsEnabledProvider), isFalse);
      expect(container.read(themeSongVolumeProvider), ThemeSongVolumeNotifier.defaultVolume);

      container.read(themeSongsEnabledProvider.notifier).setEnabled(true);
      container.read(themeSongVolumeProvider.notifier).setVolume(1.5);

      expect(container.read(themeSongsEnabledProvider), isTrue);
      expect(container.read(themeSongVolumeProvider), 1.0);
      expect(prefs.getBool(ThemeSongsEnabledNotifier.prefsKey), isTrue);
      expect(prefs.getDouble(ThemeSongVolumeNotifier.prefsKey), 1.0);

      container.read(themeSongVolumeProvider.notifier).setVolume(0.0);
      expect(container.read(themeSongVolumeProvider), ThemeSongVolumeNotifier.minVolume);
    });

    test('builds Jellyfin theme song stream URLs cleanly', () {
      final url = buildThemeSongStreamUrl(
        baseUrl: 'https://media.example.com/jellyfin/',
        songId: 'song-42',
        mediaSourceId: 'source-9',
        token: 'abc-token',
      );
      expect(
        url,
        'https://media.example.com/jellyfin/Audio/song-42/stream?Static=true&mediaSourceId=source-9&api_key=abc-token',
      );
      expect(buildThemeSongStreamUrl(baseUrl: 'https://media.example.com', songId: ''), isNull);
    });
  });

  group('ThemeSongPlayer', () {
    test('does nothing when opt-in theme songs setting is disabled', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final fakeService = _FakeJellyService();
      final backends = <_FakeThemeSongBackend>[];

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
          connectivity.connectivityStatusProvider.overrideWith(_OnlineConnectivity.new),
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(fakeService)),
          serverUrlProvider.overrideWith((ref) => 'https://jf.example.com'),
          themeSongPlayerProvider.overrideWith(
            (ref) => ThemeSongPlayer(
              ref,
              backendFactory: () {
                final backend = _FakeThemeSongBackend();
                backends.add(backend);
                return backend;
              },
            ),
          ),
        ],
      );

      final owner = Object();
      await container.read(themeSongPlayerProvider.notifier).playForItem('series-1', owner: owner);

      expect(fakeService.requestedIds, isEmpty);
      expect(backends, isEmpty);
      expect(container.read(themeSongPlayerProvider).isPlaying, isFalse);
    });

    test('plays theme song with fallback series ID and stops immediately when main player starts', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeSongsEnabledNotifier.prefsKey: true,
        ThemeSongVolumeNotifier.prefsKey: 0.40,
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeService = _FakeJellyService()
        ..responses['series-1'] = const ThemeMediaResult(
          items: <BaseItemDto>[
            BaseItemDto(id: 'theme-123'),
          ],
        );
      final backends = <_FakeThemeSongBackend>[];

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
          connectivity.connectivityStatusProvider.overrideWith(_OnlineConnectivity.new),
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(fakeService)),
          serverUrlProvider.overrideWith((ref) => 'https://jf.example.com'),
          themeSongPlayerProvider.overrideWith(
            (ref) => ThemeSongPlayer(
              ref,
              backendFactory: () {
                final backend = _FakeThemeSongBackend();
                backends.add(backend);
                return backend;
              },
            ),
          ),
        ],
      );

      final ownerA = Object();
      final ownerB = Object();

      await container.read(themeSongPlayerProvider.notifier).playForItem(
            'season-1',
            fallbackSeriesId: 'series-1',
            owner: ownerA,
          );

      expect(fakeService.requestedIds, <String>['season-1', 'series-1']);
      expect(backends, hasLength(1));
      expect(
        backends.single.openedUrls.single,
        'https://jf.example.com/Audio/theme-123/stream?Static=true&api_key=secret-token',
      );
      expect(backends.single.volumeHistory.first, 0.0);
      expect(container.read(themeSongPlayerProvider).isPlaying, isTrue);

      // Stopping with a different owner does not interrupt ownerA.
      await container.read(themeSongPlayerProvider.notifier).stopForOwner(ownerB, fadeOut: false);
      expect(container.read(themeSongPlayerProvider).isPlaying, isTrue);
      expect(backends.single.stopCount, 0);

      // Starting main media playback immediately stops theme music.
      container.read(mediaPlaybackProvider.notifier).state = MediaPlaybackModel(
        state: VideoPlayerState.fullScreen,
        playing: true,
      );
      await Future<void>.delayed(Duration.zero);

      expect(container.read(themeSongPlayerProvider).isPlaying, isFalse);
      expect(backends.single.stopCount, 1);
    });

    test('refuses to start while main player is already active', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        ThemeSongsEnabledNotifier.prefsKey: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeService = _FakeJellyService()
        ..responses['series-1'] = const ThemeMediaResult(
          items: <BaseItemDto>[BaseItemDto(id: 'theme-123')],
        );
      final backends = <_FakeThemeSongBackend>[];

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
          connectivity.connectivityStatusProvider.overrideWith(_OnlineConnectivity.new),
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(fakeService)),
          serverUrlProvider.overrideWith((ref) => 'https://jf.example.com'),
          mediaPlaybackProvider.overrideWith(
            (ref) => MediaPlaybackModel(state: VideoPlayerState.minimized, playing: true),
          ),
          themeSongPlayerProvider.overrideWith(
            (ref) => ThemeSongPlayer(
              ref,
              backendFactory: () {
                final backend = _FakeThemeSongBackend();
                backends.add(backend);
                return backend;
              },
            ),
          ),
        ],
      );

      await container.read(themeSongPlayerProvider.notifier).playForItem('series-1', owner: Object());

      expect(fakeService.requestedIds, isEmpty);
      expect(backends, isEmpty);
      expect(container.read(themeSongPlayerProvider).isPlaying, isFalse);
    });
  });
}
