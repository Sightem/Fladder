import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext, BoxFit, GlobalKey, Key, Widget;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/fake/fake_jellyfin_open_api.dart';
import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as dto;
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/channel_program.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/playback/direct_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/playback/playback_queue_state.dart';
import 'package:fladder/models/playback/tv_playback_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/audio_lyrics_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/settings/subtitle_settings_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/util/external_player_launcher.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';
import 'package:fladder/wrappers/pip_manager.dart';
import 'package:fladder/wrappers/players/base_player.dart';
import 'package:fladder/wrappers/players/player_states.dart';

AudioModel _audioItem(String id, {Duration runTime = const Duration(minutes: 4)}) {
  return AudioModel(
    id: id,
    name: 'Track $id',
    overview: OverviewModel(runTime: runTime),
    parentId: 'album-1',
    playlistId: null,
    images: null,
    parentImages: null,
    childCount: null,
    primaryRatio: null,
    userData: const UserData(),
    canDownload: false,
    canDelete: false,
    jellyType: dto.BaseItemKind.audio,
    mediaStreams: MediaStreamsModel(versionStreams: const []),
    album: 'Album',
    albumId: 'album-1',
  );
}

ItemBaseModel _videoItem(String id) {
  return ItemBaseModel(
    id: id,
    name: 'Video $id',
    overview: const OverviewModel(runTime: Duration(minutes: 45)),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: null,
    userData: const UserData(),
    canDownload: false,
    canDelete: false,
    jellyType: dto.BaseItemKind.episode,
  );
}

class _FakeLyricsService extends JellyService {
  _FakeLyricsService(Ref ref, this.handler) : super(ref, FakeJellyfinOpenApi());

  final Future<Response<dto.LyricDto?>> Function(String? itemId) handler;

  @override
  Future<Response<dto.LyricDto?>> audioItemIdLyricsGet({required String? itemId}) => handler(itemId);
}

class _FakeJellyApi extends JellyApi {
  _FakeJellyApi(this.handler);

  final Future<Response<dto.LyricDto?>> Function(String? itemId) handler;

  @override
  JellyService build() => _FakeLyricsService(ref, handler);
}

class _ThrowingPipClient implements PipClient {
  @override
  Future<bool> isSupported() => Future.error(PlatformException(code: 'UNAVAILABLE'));

  @override
  Future<bool> isAutoEnterSupported() => Future.error(PlatformException(code: 'UNAVAILABLE'));

  @override
  Future<bool> setup({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnterEnabled,
  }) async =>
      false;

  @override
  Future<void> disableAutoEnter() async {}

  @override
  Future<bool> start() async => false;

  @override
  Future<void> stop() async {}

  @override
  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {}

  @override
  void registerStateChangedObserver(void Function(bool isInPip) observer) {}

  @override
  void registerControlCallbacks({
    void Function(bool playing)? onSetPlaying,
    void Function(Duration delta)? onSkipByInterval,
    void Function()? onClosedByUser,
  }) {}

  @override
  Future<void> dispose() async {}
}

void main() {
  group('PlaybackModel.resolvedStopPosition', () {
    test('preserves actual position when audio is stopped early instead of fabricating 100% completion', () {
      final track = _audioItem('track-1', runTime: const Duration(minutes: 5));
      final model = PlaybackModel(
        playbackInfo: null,
        item: track,
        media: const Media(url: 'https://jf.example/Audio/track-1/stream'),
      );

      final earlyStop = model.resolvedStopPosition(const Duration(seconds: 5), const Duration(minutes: 5));
      expect(earlyStop, const Duration(seconds: 5));
      expect(UserData.isPlayed(earlyStop, const Duration(minutes: 5)), isNull);
    });

    test('preserves natural completion position when full duration is passed', () {
      final track = _audioItem('track-2', runTime: const Duration(minutes: 4));
      final model = PlaybackModel(
        playbackInfo: null,
        item: track,
        media: const Media(url: 'https://jf.example/Audio/track-2/stream'),
      );

      final completed = model.resolvedStopPosition(const Duration(minutes: 4), const Duration(minutes: 4));
      expect(completed, const Duration(minutes: 4));
      expect(UserData.isPlayed(completed, const Duration(minutes: 4)), isTrue);
    });
  });

  group('PlaybackQueueState section remove & reorder', () {
    test('removeSectionItem(existing, 0) deletes item after current playing, not queue[0]', () {
      final items = [_audioItem('a'), _audioItem('b'), _audioItem('c'), _audioItem('d')];
      final state = PlaybackQueueState.fromQueue(items, initialItemId: 'b');

      // Display existing items after 'b' are ['c', 'd']. Index 0 must remove 'c', keeping 'a' and 'b'.
      final updated = state.removeSectionItem(
        AudioQueueSection.existing,
        0,
        currentPlayingId: 'b',
        wrapAround: false,
      );

      expect(updated.queue.map((e) => e.id).toList(), ['a', 'b', 'd']);
    });

    test('removeSectionItem & reorderSection on nextUp preserve currently playing nextUpQueue[0]', () {
      final main = [_audioItem('m1'), _audioItem('m2')];
      final nextUp = [_audioItem('n0'), _audioItem('n1'), _audioItem('n2')];
      final state = PlaybackQueueState.fromQueue(main, initialItemId: 'm1').copyWith(
        nextUpQueue: nextUp,
        playingFromNextUp: true,
      );

      // Visible nextUp items are ['n1', 'n2']; reordering 0 -> 1 swaps 'n1' and 'n2', keeping 'n0' at 0.
      final reordered = state.reorderSection(AudioQueueSection.nextUp, 0, 1);
      expect(reordered.nextUpQueue.map((e) => e.id).toList(), ['n0', 'n2', 'n1']);

      // Removing visible index 0 removes 'n2', keeping currently playing 'n0'.
      final removed = reordered.removeSectionItem(AudioQueueSection.nextUp, 0, currentPlayingId: 'n0');
      expect(removed.nextUpQueue.map((e) => e.id).toList(), ['n0', 'n1']);
    });

    test('removeItemById repairs mainQueueCurrentId when anchor item is removed', () {
      final items = [_audioItem('a'), _audioItem('b'), _audioItem('c')];
      final state = PlaybackQueueState.fromQueue(items, initialItemId: 'b');

      final updated = state.removeItemById('b');
      expect(updated.queue.map((e) => e.id).toList(), ['a', 'c']);
      expect(updated.mainQueueCurrentId, 'a');
      expect(updated.nextItem('b')?.id, 'c');
    });
  });

  group('URL scheme validation', () {
    test('PlaybackModelHelper.validateHttpVideoUrl allows only http and https', () {
      expect(PlaybackModelHelper.validateHttpVideoUrl('https://media.example.com/live/1.m3u8'), isNotNull);
      expect(PlaybackModelHelper.validateHttpVideoUrl('http://192.168.1.5:8096/stream.ts'), isNotNull);
      expect(PlaybackModelHelper.validateHttpVideoUrl('smb://nas/movies/film.mkv'), isNull);
      expect(PlaybackModelHelper.validateHttpVideoUrl('file://server/share/film.mkv'), isNull);
      expect(PlaybackModelHelper.validateHttpVideoUrl('ftp://nas/film.mkv'), isNull);
      expect(PlaybackModelHelper.validateHttpVideoUrl('/mnt/media/film.mkv'), isNull);
    });

    test('buildExternalPlayerUri rejects non-http/https schemes and buildDirectStreamUrl supports audio', () {
      expect(buildExternalPlayerUri(ExternalPlayerId.infuse, 'file://etc/passwd'), isNull);
      expect(buildExternalPlayerUri(ExternalPlayerId.systemDefault, 'smb://nas/video.mkv'), isNull);
      expect(buildExternalPlayerUri(ExternalPlayerId.systemChooser, 'intent://host/path'), isNull);
      expect(buildExternalPlayerUri(ExternalPlayerId.vlcAndroid, 'javascript://alert(1)'), isNull);

      final audioUrl = buildDirectStreamUrl(
        baseUrl: 'https://jf.example',
        itemId: 'song-1',
        token: 'tok',
        isAudio: true,
      );
      expect(audioUrl, 'https://jf.example/Audio/song-1/stream?Static=true&mediaSourceId=song-1&api_key=tok');
    });
  });

  group('TvPlaybackModel.resolvedMediaSourceId', () {
    test('uses mediaSource/channel id rather than mutable EPG program id', () {
      final now = DateTime.now();
      final program = ChannelProgram(
        id: 'prog-999',
        channelId: 'chan-42',
        name: 'Evening News',
        officialRating: '',
        productionYear: 2026,
        indexNumber: 0,
        parentIndexNumber: 0,
        startDate: now.subtract(const Duration(minutes: 10)),
        endDate: now.add(const Duration(minutes: 20)),
        isSeries: false,
      );
      final channel = ChannelModel(
        channelId: 'chan-42',
        id: 'chan-42',
        name: 'News HD',
        startDate: now,
        endDate: now.add(const Duration(hours: 1)),
        iCurrentProgram: program,
        overview: const OverviewModel(),
        parentId: null,
        playlistId: null,
        images: null,
        childCount: null,
        primaryRatio: null,
        userData: const UserData(),
        canDownload: false,
        canDelete: false,
      );

      final modelNoSource = TvPlaybackModel(
        channel: channel,
        currentProgram: program,
        item: _videoItem('prog-999'),
      );
      expect(modelNoSource.item.id, 'prog-999');
      expect(modelNoSource.resolvedMediaSourceId, 'chan-42');

      final modelWithSource = TvPlaybackModel(
        channel: channel,
        currentProgram: program,
        item: _videoItem('prog-999'),
        playbackInfo: const dto.PlaybackInfoResponse(
          mediaSources: [dto.MediaSourceInfo(id: 'source-live-1')],
        ),
      );
      expect(modelWithSource.resolvedMediaSourceId, 'source-live-1');
    });
  });

  group('AudioLyricsNotifier & AudioLyricsState', () {
    test('precomputes lines once and returns identical list across reads until rawLines changes', () {
      final state = AudioLyricsState(
        itemId: 'song-1',
        rawLines: const [
          SyncedLyricLine(text: 'Line 1', start: Duration(seconds: 2)),
          SyncedLyricLine(text: 'Line 2', start: Duration(seconds: 20)),
        ],
      );

      expect(identical(state.lines, state.lines), isTrue);
      expect(state.lines.length, 3); // Line 1, instrumental gap at 12s, Line 2

      final activeUpdated = state.copyWith(activeLineIndex: 1);
      expect(identical(activeUpdated.lines, state.lines), isTrue);
    });

    test('generation guard drops stale Track A response after Track B loads and handles errors', () async {
      final completerA = Completer<Response<dto.LyricDto?>>();
      final completerB = Completer<Response<dto.LyricDto?>>();

      final container = ProviderContainer(
        overrides: [
          jellyApiProvider.overrideWith(() => _FakeJellyApi((itemId) {
                if (itemId == 'track-a') return completerA.future;
                if (itemId == 'track-b') return completerB.future;
                return Future.error(Exception('network down'));
              })),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(audioLyricsProvider.notifier);

      final futureA = notifier.loadForTrack('track-a');
      final futureB = notifier.loadForTrack('track-b');

      completerB.complete(Response(
        http.Response('', 200),
        const dto.LyricDto(
          metadata: dto.LyricMetadata(isSynced: true),
          lyrics: [dto.LyricLine(text: 'Track B lyric', start: 20000000)],
        ),
      ));
      await futureB;

      completerA.complete(Response(
        http.Response('', 200),
        const dto.LyricDto(
          metadata: dto.LyricMetadata(isSynced: true),
          lyrics: [dto.LyricLine(text: 'Track A stale lyric', start: 10000000)],
        ),
      ));
      await futureA;

      final afterRace = container.read(audioLyricsProvider);
      expect(afterRace.itemId, 'track-b');
      expect(afterRace.rawLines.single.text, 'Track B lyric');
      expect(afterRace.loading, isFalse);

      // Network failure must reset loading to false without throwing.
      await notifier.loadForTrack('track-err');
      final afterErr = container.read(audioLyricsProvider);
      expect(afterErr.itemId, 'track-err');
      expect(afterErr.loading, isFalse);
      expect(afterErr.hasLyrics, isFalse);
    });
  });

  group('PipManager error resilience', () {
    test('swallows PlatformException in isSupported and returns false', () async {
      final manager = PipManager(client: _ThrowingPipClient());
      expect(await manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true), isFalse);
      expect(await manager.enter(), isFalse);
      await manager.dispose();
    });
  });

  group('MediaControlsWrapper lifecycle serialization', () {
    Future<SharedPreferences> mockPrefs() async {
      SharedPreferences.setMockInitialValues({});
      return SharedPreferences.getInstance();
    }

    test('dispose() during init() AudioService await prevents leaking a new player', () async {
      final prefs = await mockPrefs();
      final audioServiceGate = Completer<void>();
      final createdPlayers = <_RecordingBasePlayer>[];

      late MediaControlsWrapper wrapper;
      final wrapperProvider = Provider<MediaControlsWrapper>((ref) {
        return MediaControlsWrapper(
          ref: ref,
          audioServiceInit: () => audioServiceGate.future,
          playerFactory: () {
            final p = _RecordingBasePlayer('configured-${createdPlayers.length}');
            createdPlayers.add(p);
            return p;
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          videoPlayerSettingsProvider.overrideWith((ref) => _FixedVideoPlayerSettingsNotifier(ref)),
          subtitleSettingsProvider.overrideWith((ref) => _FixedSubtitleSettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      wrapper = container.read(wrapperProvider);

      final initFuture = wrapper.init();
      await Future<void>.delayed(Duration.zero);

      final disposeFuture = wrapper.dispose();
      audioServiceGate.complete();

      await Future.wait([initFuture, disposeFuture]);

      expect(wrapper.hasPlayer, isFalse);
      expect(createdPlayers, isEmpty);
    });

    test('dispose() during in-flight player.init() serializes teardown and allows clean re-init', () async {
      final prefs = await mockPrefs();
      final firstInitStarted = Completer<void>();
      final firstInitGate = Completer<void>();
      final createdPlayers = <_RecordingBasePlayer>[];

      final wrapperProvider = Provider<MediaControlsWrapper>((ref) {
        return MediaControlsWrapper(
          ref: ref,
          audioServiceInit: () async {},
          playerFactory: () {
            final idx = createdPlayers.length;
            final p = _RecordingBasePlayer(
              'configured-$idx',
              onInitStarted: idx == 0 ? firstInitStarted : null,
              initGate: idx == 0 ? firstInitGate : null,
            );
            createdPlayers.add(p);
            return p;
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          videoPlayerSettingsProvider.overrideWith((ref) => _FixedVideoPlayerSettingsNotifier(ref)),
          subtitleSettingsProvider.overrideWith((ref) => _FixedSubtitleSettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      final wrapper = container.read(wrapperProvider);

      final initFuture = wrapper.init();
      await firstInitStarted.future;

      final disposeFuture = wrapper.dispose();
      firstInitGate.complete();

      await Future.wait([initFuture, disposeFuture]);

      expect(wrapper.hasPlayer, isFalse);
      expect(createdPlayers, hasLength(1));
      expect(createdPlayers.single.disposeCount, 1);

      // Re-initializing the same wrapper after dispose() (VideoPlayerNotifier._initInternal pattern) works cleanly.
      await wrapper.init();
      expect(wrapper.hasPlayer, isTrue);
      expect(createdPlayers, hasLength(2));
      expect(createdPlayers.last.initCount, 1);
      expect(createdPlayers.last.disposeCount, 0);

      await wrapper.dispose();
      expect(wrapper.hasPlayer, isFalse);
      expect(createdPlayers.last.disposeCount, 1);
    });

    test('loadAudioQueue() and loadVideo() serialize _setupInternal with no concurrent overlap', () async {
      final prefs = await mockPrefs();
      final concurrency = _InitConcurrencyTracker();
      final audioInitStarted = Completer<void>();
      final audioInitGate = Completer<void>();
      final videoInitStarted = Completer<void>();
      final videoInitGate = Completer<void>();

      final audioPlayers = <_RecordingBasePlayer>[];
      final videoPlayers = <_RecordingBasePlayer>[];

      final wrapperProvider = Provider<MediaControlsWrapper>((ref) {
        return MediaControlsWrapper(
          ref: ref,
          audioServiceInit: () async {},
          playerFactory: () {
            final idx = videoPlayers.length;
            final p = _RecordingBasePlayer(
              'video-$idx',
              tracker: concurrency,
              onInitStarted: idx == 0 ? videoInitStarted : null,
              initGate: idx == 0 ? videoInitGate : null,
            );
            videoPlayers.add(p);
            return p;
          },
          audioQueuePlayerFactory: () {
            final idx = audioPlayers.length;
            final p = _RecordingBasePlayer(
              'audio-$idx',
              tracker: concurrency,
              onInitStarted: idx == 0 ? audioInitStarted : null,
              initGate: idx == 0 ? audioInitGate : null,
            );
            audioPlayers.add(p);
            return p;
          },
        );
      });

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          videoPlayerSettingsProvider.overrideWith(
            (ref) => _FixedVideoPlayerSettingsNotifier(
              ref,
              VideoPlayerSettingsModel(playerOptions: PlayerOptions.libMDK),
            ),
          ),
          subtitleSettingsProvider.overrideWith((ref) => _FixedSubtitleSettingsNotifier(ref)),
        ],
      );
      addTearDown(container.dispose);

      final wrapper = container.read(wrapperProvider);

      final videoModel = DirectPlaybackModel(
        item: _videoItem('vid-1'),
        media: const Media(url: 'https://example.com/video.mp4'),
      );

      // Start loadAudioQueue() and pause inside its _setupInternal(audioPlayer).
      final audioFuture = wrapper.loadAudioQueue([_audioItem('aud-1')], 0, Duration.zero, false);
      await audioInitStarted.future;

      // Concurrently request loadVideo() while loadAudioQueue() is mid-setup.
      final videoFuture = wrapper.loadVideo(videoModel, Duration.zero, false);
      await Future<void>.delayed(Duration.zero);

      // Video player must NOT have started initializing while audio player setup is still running.
      expect(videoPlayers, isEmpty);
      expect(concurrency.maxConcurrentInits, 1);

      // Release audio setup; loadAudioQueue sees stale generation, then loadVideo proceeds cleanly.
      audioInitGate.complete();
      await videoInitStarted.future;
      videoInitGate.complete();

      await Future.wait([audioFuture, videoFuture]);

      expect(concurrency.maxConcurrentInits, 1);
      expect(audioPlayers, hasLength(1));
      expect(videoPlayers, hasLength(1));
      expect(audioPlayers.single.disposeCount, 1);
      expect(videoPlayers.single.loadVideoUrls, ['https://example.com/video.mp4']);
      expect(wrapper.hasPlayer, isTrue);

      await wrapper.dispose();
      expect(videoPlayers.single.disposeCount, 1);
    });
  });
}

class _FixedVideoPlayerSettingsNotifier extends VideoPlayerSettingsProviderNotifier {
  _FixedVideoPlayerSettingsNotifier(super.ref, [VideoPlayerSettingsModel? fixed])
      : _fixed = fixed ?? VideoPlayerSettingsModel();

  final VideoPlayerSettingsModel _fixed;

  @override
  VideoPlayerSettingsModel get state => _fixed;
}

class _FixedSubtitleSettingsNotifier extends SubtitleSettingsNotifier {
  _FixedSubtitleSettingsNotifier(super.ref);
}

class _InitConcurrencyTracker {
  int activeInits = 0;
  int maxConcurrentInits = 0;
}

class _RecordingBasePlayer extends BasePlayer {
  _RecordingBasePlayer(
    this.label, {
    this.tracker,
    this.onInitStarted,
    this.initGate,
  });

  final String label;
  final _InitConcurrencyTracker? tracker;
  final Completer<void>? onInitStarted;
  final Completer<void>? initGate;

  final StreamController<PlayerState> _controller = StreamController<PlayerState>.broadcast();
  int initCount = 0;
  int disposeCount = 0;
  final List<String> loadVideoUrls = [];

  @override
  Stream<PlayerState> get stateStream => _controller.stream;

  @override
  Future<void> init(VideoPlayerSettingsModel settings, {bool lowResourceMode = false}) async {
    initCount++;
    if (tracker != null) {
      tracker!.activeInits++;
      if (tracker!.activeInits > tracker!.maxConcurrentInits) {
        tracker!.maxConcurrentInits = tracker!.activeInits;
      }
    }
    try {
      if (onInitStarted != null && !onInitStarted!.isCompleted) {
        onInitStarted!.complete();
      }
      if (initGate != null) {
        await initGate!.future;
      }
    } finally {
      if (tracker != null) {
        tracker!.activeInits--;
      }
    }
  }

  @override
  Future<void> dispose() async {
    disposeCount++;
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }

  @override
  Future<void> loadVideo(String url, bool play, {Duration startPosition = Duration.zero}) async {
    loadVideoUrls.add(url);
  }

  @override
  Widget? videoWidget(Key key, BoxFit fit) => null;

  @override
  Widget? subtitles(bool showOverlay, {GlobalKey? controlsKey}) => null;

  @override
  Future<void> open(BuildContext context) async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> playOrPause() async {}

  @override
  Future<void> loop(bool loop) async {}

  @override
  Future<Uint8List?> takeScreenshot() async => null;

  @override
  Future<int> setSubtitleTrack(SubStreamModel? model, PlaybackModel playbackModel) async => -1;

  @override
  Future<int> setAudioTrack(AudioStreamModel? model, PlaybackModel playbackModel) async => -1;
}
