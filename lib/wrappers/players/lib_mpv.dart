import 'dart:async';
import 'dart:developer';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:async/async.dart';
import 'package:audio_session/audio_session.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' as mpv;
import 'package:media_kit_video/media_kit_video.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/settings/subtitle_settings_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/audio_enhancement_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/settings/subtitle_settings_provider.dart';
import 'package:fladder/providers/video_picture_provider.dart';
import 'package:fladder/screens/video_player/video_player.dart' as video_screen;
import 'package:fladder/util/subtitle_position_calculator.dart';
import 'package:fladder/wrappers/players/base_player.dart';
import 'package:fladder/wrappers/players/player_states.dart';

class LibMPV extends BasePlayer {
  mpv.Player? _player;
  VideoController? _controller;
  Duration _subtitleOffset = Duration.zero;
  Duration _audioDelay = Duration.zero;
  bool _forceInternalSubtitles = false;
  bool _secondarySubActive = false;
  bool _audioOnlyMode = false;
  String _currentSubCodec = '';
  final ValueNotifier<bool> _internalSubtitleRenderer = ValueNotifier(false);

  final StreamController<PlayerState> _stateController = StreamController.broadcast();
  @override
  Stream<PlayerState> get stateStream => _stateController.stream;

  bool _replayGainFallbackLogged = false;
  String _replayGainAf = '';
  AudioEnhancementState _audioEnhancement = const AudioEnhancementState();
  VideoPlayerSettingsModel _settings = VideoPlayerSettingsModel();
  bool _lowResourceMode = false;

  RestartableTimer? _retryTimer;

  /// Broken-timestamp fallback, see [_onMpvLog].
  int _invalidTimestampWarnings = 0;
  DateTime? _invalidTimestampWindowStart;
  bool _fixedFrameRateTiming = false;
  static const _invalidTimestampThreshold = 8;
  static const _invalidTimestampWindow = Duration(seconds: 5);
  DateTime _firstLoadAttempt = DateTime.now();
  final Duration _maxRetryDuration = const Duration(minutes: 1);
  final Duration _currentRetryDuration = const Duration(seconds: 5);
  Completer<void>? _loadCompleter;
  int _loadGeneration = 0;
  StreamSubscription<bool>? _loadBufferingSub;
  StreamSubscription<Duration>? _loadDurationSub;
  final List<StreamSubscription> _playerStreamSubs = [];
  double _preferredVolume = 100;
  double _fadeMultiplier = 1.0;
  int _crossfadeGeneration = 0;
  Timer? _fadeTimer;
  Duration get playPauseFadeDuration => const Duration(milliseconds: 175);
  AudioSession? _audioSession;

  bool _musicPaused = false;
  bool _loopFile = false;
  bool _finishCrossfade = false;
  int pauseCount = 0;
  final StreamController<int> _playlistIndexController = StreamController.broadcast();
  bool _musicPlaybackMode = false;

  void setMusicPlaybackMode(bool enabled) {
    _musicPlaybackMode = enabled;
    if (!enabled) _musicPaused = false;
    setState(lastState);
  }

  Future<void> setupAudioSession() async {
    _audioSession = await AudioSession.instance;
    if (!kIsWeb && Platform.isIOS) {
      await _audioSession?.configure(const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionMode: AVAudioSessionMode.moviePlayback,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.movie,
          flags: AndroidAudioFlags.none,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: true,
      ));
    } else {
      await _audioSession?.configure(const AudioSessionConfiguration.music());
    }
  }

  Future<void> updateSettings(VideoPlayerSettingsModel settings) async {
    _settings = settings;
  }

  @override
  Future<void> init(VideoPlayerSettingsModel settings, {bool lowResourceMode = false}) async {
    _settings = settings;
    _lowResourceMode = lowResourceMode;
    await dispose();

    mpv.MediaKit.ensureInitialized();

    final player = await _createPlayer();
    _player = player;
    _controller = _createVideoController(player);
    _setupPlayerStreams(player);

    if (player.platform is mpv.NativePlayer) {
      await _observeSubCodec(player);
      await setupAudioSession();
    }

    await _applyReplayGainSettings();
  }

  VideoController _createVideoController(mpv.Player player) {
    return VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: _settings.hardwareAccel,
        hwdec: !kIsWeb && Platform.isIOS ? (_settings.hardwareAccel ? 'videotoolbox-copy' : 'no') : null,
      ),
    );
  }

  Future<void> _observeSubCodec(mpv.Player player) async {
    if (player.platform is! mpv.NativePlayer) return;
    final nativePlayer = player.platform as dynamic;
    await nativePlayer.observeProperty('current-tracks/sub/codec', (String codec) async {
      if (!identical(player, _player)) return;
      _currentSubCodec = codec;
      await _syncSubtitleRendererVisibility();
    });
  }

  Future<void> _disposePlayerInstance(mpv.Player? player) async {
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }

  static String _redactUrlForLogs(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      final queryIdx = url.indexOf('?');
      return queryIdx >= 0 ? '${url.substring(0, queryIdx)}?<redacted>' : url;
    }
    return uri.hasQuery ? '${uri.origin}${uri.path}?<redacted>' : '${uri.origin}${uri.path}';
  }

  Future<mpv.Player> _createPlayer() async {
    final configuredBufferMb = _settings.bufferSize > 0 ? _settings.bufferSize : 32;
    final effectiveBufferMb = _lowResourceMode ? math.min(configuredBufferMb, 64) : configuredBufferMb;
    final player = mpv.Player(
      configuration: mpv.PlayerConfiguration(
        title: "nl.jknaapen.fladder",
        libassAndroidFont: libassFallbackFont,
        libassAndroidFontName: libassFallbackFontName,
        libass: !kIsWeb && _settings.useLibass,
        bufferSize: effectiveBufferMb * 1024 * 1024,
        iosManageAudioSession: false,
        // Warnings are needed for the broken-timestamp fallback in [_onMpvLog].
        logLevel: mpv.MPVLogLevel.warn,
      ),
    );
    if (player.platform is mpv.NativePlayer) {
      final native = player.platform as dynamic;
      await native.setProperty('force-seekable', 'yes');
      await native.setProperty('gapless-audio', 'yes');
      await native.setProperty('cache', 'yes');
      await native.setProperty('network-timeout', '60');
      await native.setProperty('stream-buffer-size', '4M');
      await native.setProperty('prefetch-playlist', 'yes');
      if (defaultTargetPlatform == TargetPlatform.android) {
        await native.setProperty('ao', 'audiotrack');
      }
    }
    await player.setPlaylistMode(_loopFile ? mpv.PlaylistMode.single : mpv.PlaylistMode.none);
    return player;
  }

  void finishCrossfade() => _finishCrossfade = true;

  Future<void> setLoopFile(bool enabled) async {
    if (_loopFile == enabled) return;
    _loopFile = enabled;
    await _player?.setPlaylistMode(enabled ? mpv.PlaylistMode.single : mpv.PlaylistMode.none);
  }

  void _cancelPendingLoad() {
    _loadGeneration++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _loadBufferingSub?.cancel();
    _loadBufferingSub = null;
    _loadDurationSub?.cancel();
    _loadDurationSub = null;
    _loadCompleter = null;
  }

  @override
  Future<void> dispose() async {
    unawaited(_audioSession?.setActive(false));
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _crossfadeGeneration++;
    _cancelPendingLoad();
    _cancelPlayerStreams();
    final oldPlayer = _player;
    _player = null;
    _controller = null;
    await _disposePlayerInstance(oldPlayer);
  }

  void setState(PlayerState state) {
    final newState = state.update(
      playing: _musicPlaybackMode ? !_musicPaused : state.playing,
    );
    lastState = newState;
    _stateController.add(newState);
  }

  void _cancelPlayerStreams() {
    for (final sub in _playerStreamSubs) {
      sub.cancel();
    }
    _playerStreamSubs.clear();
  }

  void _setupPlayerStreams(mpv.Player player) {
    _playerStreamSubs.addAll([
      player.stream.playing.listen((value) {
        setState(lastState.update(playing: value));
      }),
      player.stream.buffering.listen((value) => setState(lastState.update(buffering: value))),
      player.stream.position.listen((value) => setState(lastState.update(position: value))),
      player.stream.duration.listen((value) => setState(lastState.update(duration: value))),
      player.stream.volume.listen((value) {
        setState(lastState.update(volume: value));
      }),
      player.stream.rate.listen((value) => setState(lastState.update(rate: value))),
      player.stream.buffer.listen((value) => setState(lastState.update(buffer: value))),
      player.stream.completed.listen((value) => setState(lastState.update(completed: value))),
      player.stream.playlist.listen((value) => _playlistIndexController.add(value.index)),
      player.stream.log.listen(_onMpvLog),
    ]);
  }

  /// Some files carry decode-order timestamps on a B-frame stream - an mp4
  /// muxed without composition offsets, for one. ffmpeg's own decoders repair
  /// that from the packet dts, but the MediaCodec decoder on Android hands mpv
  /// no dts at all, so mpv sees the timestamps run backwards, drops the "late"
  /// frames and plays at half the frame rate. mpv's fixed-frame-rate timing
  /// mode ignores the decoder timestamps and shows frames in output order at
  /// the container's rate, which is exactly right for such a file, so switch
  /// to it once the warnings pile up. Reset per file in [loadVideo].
  void _onMpvLog(mpv.PlayerLog entry) {
    if (_fixedFrameRateTiming || !entry.text.startsWith('Invalid video timestamp')) return;
    final now = DateTime.now();
    final windowStart = _invalidTimestampWindowStart;
    if (windowStart == null || now.difference(windowStart) > _invalidTimestampWindow) {
      _invalidTimestampWindowStart = now;
      _invalidTimestampWarnings = 0;
    }
    if (++_invalidTimestampWarnings < _invalidTimestampThreshold) return;
    _fixedFrameRateTiming = true;
    log('LibMPV: decoder timestamps are broken, switching to fixed-frame-rate timing');
    unawaited(_setCorrectPts(false));
  }

  Future<void> _setCorrectPts(bool enabled) async {
    final native = _player?.platform;
    if (native is mpv.NativePlayer) {
      await (native as dynamic).setProperty('correct-pts', enabled ? 'yes' : 'no');
    }
  }

  Future<void> crossfadeToUrl(String url, Duration startPosition, {double? replayGainDb}) async {
    if (!_settings.enableCrossfade || !VideoPlayerSettingsModel.crossfadeSupportedOnCurrentPlatform) {
      await _applyReplayGainSettings(trackGainDb: replayGainDb);
      await loadVideo(url, true, startPosition: startPosition);
      return;
    }

    final oldPlayer = _player;
    if (oldPlayer == null) {
      await loadVideo(url, true, startPosition: startPosition);
      return;
    }
    _finishCrossfade = false;
    final generation = ++_crossfadeGeneration;

    const stepMs = 16;
    final steps = math.max(1, _settings.crossfadeDurationMs ~/ stepMs);

    final incomingPlayer = await _createPlayer();
    if (generation != _crossfadeGeneration || !identical(_player, oldPlayer)) {
      await _disposePlayerInstance(incomingPlayer);
      return;
    }

    if (incomingPlayer.platform is mpv.NativePlayer) {
      await (incomingPlayer.platform as dynamic).setProperty('start', '${startPosition.inMilliseconds / 1000}');
    }

    await _applyReplayGainSettings(trackGainDb: replayGainDb, targetPlayer: incomingPlayer);
    if (generation != _crossfadeGeneration || !identical(_player, oldPlayer)) {
      await _disposePlayerInstance(incomingPlayer);
      return;
    }

    _fadeTimer?.cancel();
    _fadeTimer = null;
    await incomingPlayer.setVolume(0.0);
    await incomingPlayer.open(mpv.Media(url), play: true);
    if (generation != _crossfadeGeneration || !identical(_player, oldPlayer)) {
      await _disposePlayerInstance(incomingPlayer);
      return;
    }

    final fromVolume = oldPlayer.state.volume.clamp(0.0, 100.0);

    bool aborted = false;
    for (var i = 1; i <= steps; i++) {
      if (generation != _crossfadeGeneration || !identical(_player, oldPlayer)) {
        aborted = true;
        break;
      }
      if (_musicPaused || _finishCrossfade) break;
      final progress = i / steps;
      await oldPlayer.setVolume(fromVolume * (1.0 - progress));
      await incomingPlayer.setVolume(_preferredVolume * progress);
      if (i < steps) await Future.delayed(const Duration(milliseconds: stepMs));
    }

    if (aborted || generation != _crossfadeGeneration || !identical(_player, oldPlayer)) {
      await _disposePlayerInstance(incomingPlayer);
      return;
    }

    _cancelPlayerStreams();
    _player = incomingPlayer;
    _controller = null;
    _setupPlayerStreams(incomingPlayer);
    await _observeSubCodec(incomingPlayer);

    _retryTimer?.cancel();
    _retryTimer = null;
    _loadCompleter = null;

    unawaited(_disposePlayerInstance(oldPlayer));

    if (_musicPaused) {
      _fadeTimer?.cancel();
      _fadeTimer = null;
      await incomingPlayer.pause();
    } else {
      await incomingPlayer.setVolume(_preferredVolume);
    }

    setState(lastState.update(
      playing: incomingPlayer.state.playing,
      buffering: incomingPlayer.state.buffering,
      position: incomingPlayer.state.position,
      duration: incomingPlayer.state.duration,
      volume: _preferredVolume,
      buffer: incomingPlayer.state.buffer,
      completed: false,
    ));
  }

  @override
  Future<void> loadVideo(String url, bool play, {Duration startPosition = Duration.zero}) async {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeMultiplier = 1.0;
    _crossfadeGeneration++;
    _cancelPendingLoad();
    if (!_musicPlaybackMode && _controller == null && _player != null) {
      _controller = _createVideoController(_player!);
    }
    final generation = _loadGeneration;
    final loadCompleter = Completer<void>();
    _loadCompleter = loadCompleter;
    _firstLoadAttempt = DateTime.now();

    _invalidTimestampWarnings = 0;
    _invalidTimestampWindowStart = null;
    if (_fixedFrameRateTiming) {
      _fixedFrameRateTiming = false;
      await _setCorrectPts(true);
    }
    if (_subtitleOffset != Duration.zero) {
      await setSubtitleOffset(Duration.zero);
    }
    if (_audioDelay != Duration.zero) {
      await setAudioDelay(Duration.zero);
    }
    if (_secondarySubActive) {
      await _clearSecondarySubtitle();
    }
    if (_audioOnlyMode) {
      await setAudioOnlyMode(false);
    }
    await setAbLoop(null, null);

    await _player?.setVolume(_preferredVolume);
    await setStartPosition(startPosition);

    if (play) {
      unawaited(_audioSession?.setActive(true));
    }

    await _player?.open(mpv.Media(url), play: play);

    if (_player == null || generation != _loadGeneration) return;

    _retryTimer = RestartableTimer(
      _currentRetryDuration,
      () async {
        await Future.delayed(const Duration(milliseconds: 150));
        if (_player == null || generation != _loadGeneration) return;
        if (_player!.state.buffering == false && _player!.state.duration > Duration.zero) {
          _finishedLoading();
          return;
        }
        if (DateTime.now().isAfter(_firstLoadAttempt.add(_maxRetryDuration))) {
          log("Max retry duration reached, stopping retries.");
          _retryTimer?.cancel();
          _retryTimer = null;
        } else if (!await _isPlayerIdle()) {
          if (_player == null || generation != _loadGeneration) return;
          // mpv is still opening the file, it just hasn't reported a duration yet. That is normal for
          // slow starts such as a server-side transcode or a high-latency connection, and reopening
          // here would abort a load that is making progress. A load that really hangs is ended by
          // mpv's own network-timeout, which leaves the player idle and is retried below.
          log("Video is still loading, waiting before retrying");
          _retryTimer?.reset();
        } else {
          if (_player == null || generation != _loadGeneration) return;
          log("Retrying to load video ${_redactUrlForLogs(url)}");
          await setStartPosition(startPosition);
          if (play) {
            unawaited(_audioSession?.setActive(true));
          }
          await _player?.open(mpv.Media(url), play: play);
          if (generation == _loadGeneration) {
            _retryTimer?.reset();
          }
        }
      },
    );

    // Wait for the player to be ready (check immediately in case open() already settled).
    if (!loadCompleter.isCompleted &&
        _player?.state.buffering == false &&
        (_player?.state.duration ?? Duration.zero) > Duration.zero) {
      _finishedLoading();
    }
    if (!loadCompleter.isCompleted) {
      void onReady() {
        if (generation != _loadGeneration || loadCompleter.isCompleted) return;
        _finishedLoading();
      }

      _loadBufferingSub = _player?.stream.buffering.listen((event) {
        if (event == false && (_player?.state.duration ?? Duration.zero) > Duration.zero) {
          onReady();
        }
      });
      _loadDurationSub = _player?.stream.duration.listen((event) {
        if (event > Duration.zero && _player?.state.buffering == false) onReady();
      });
    }

    loadCompleter.future.then(
      (value) async {
        if (generation != _loadGeneration) return;
        // Backup seek in case property didn't work
        if (startPosition != Duration.zero && (_player?.state.position.inSeconds ?? 0) < startPosition.inSeconds - 5) {
          await _player?.seek(startPosition);
        }
      },
    );
    return setState(lastState.update(buffering: true));
  }

  /// Whether mpv has nothing loaded, which after a load means the load failed or ended.
  Future<bool> _isPlayerIdle() async {
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return true;
    try {
      return await (platform as dynamic).getProperty('idle-active') == 'yes';
    } catch (_) {
      return true;
    }
  }

  /// Apply ReplayGain normalization for the given [item] before loading it.
  /// Call this before [loadVideo] when starting an audio queue item.
  Future<void> applyReplayGainForItem(ItemBaseModel? item) async {
    final gain = item is AudioModel ? item.normalizationGain : null;
    await _applyReplayGainSettings(trackGainDb: gain != null && gain.isFinite ? gain : null);
  }

  double get _replayGainVolumeOffsetDb {
    return _settings.replayGainVolumeLevel.replayGainOffsetDb;
  }

  Future<void> _applyReplayGainSettings({double? trackGainDb, mpv.Player? targetPlayer}) async {
    final player = targetPlayer ?? _player;
    if (player?.platform is! mpv.NativePlayer) {
      return;
    }

    final nativePlayer = player!.platform as dynamic;

    if (!_settings.enableReplayGain) {
      try {
        await nativePlayer.setProperty('replaygain', 'no');
      } catch (_) {}
      _replayGainAf = '';
      await _applyAudioFilterChain(targetPlayer: player);
      return;
    }

    final replayGainOffsetDb = clampReplayGainDb(_replayGainVolumeOffsetDb);
    final replayGainFallbackDb = _settings.replayGainVolumeLevel.adjustedReplayGainDb(trackGainDb);

    try {
      await nativePlayer.setProperty('replaygain', 'track');
      await nativePlayer.setProperty('replaygain-clip', 'yes');
      await nativePlayer.setProperty('replaygain-fallback', '$replayGainFallbackDb');
      await nativePlayer.setProperty('replaygain-preamp', '$replayGainOffsetDb');
      _replayGainAf = '';
      _replayGainFallbackLogged = false;
      await _applyAudioFilterChain(targetPlayer: player);
    } catch (error, stackTrace) {
      if (!_replayGainFallbackLogged) {
        log('ReplayGain unsupported by current mpv backend, falling back to loudnorm. $error\n$stackTrace');
      }
      _replayGainFallbackLogged = true;

      final gainFilter = ',volume=${replayGainFallbackDb}dB';
      _replayGainAf = 'format=stereo,loudnorm$gainFilter';
      await _applyAudioFilterChain(targetPlayer: player);
    }
  }

  Future<void> _applyAudioFilterChain({mpv.Player? targetPlayer}) async {
    final player = targetPlayer ?? _player;
    if (player?.platform is! mpv.NativePlayer) return;
    final nativePlayer = player!.platform as dynamic;

    final parts = <String>[
      if (_replayGainAf.isNotEmpty) _replayGainAf,
      if (_audioEnhancement.mpvFilterChain.isNotEmpty) _audioEnhancement.mpvFilterChain,
    ];
    final chain = parts.join(',');
    try {
      await nativePlayer.setProperty('af', chain);
    } catch (error, stackTrace) {
      log('Unable to set audio filter chain "$chain", trying fallback. $error\n$stackTrace');
      final fallbackParts = <String>[
        if (_replayGainAf.isNotEmpty) _replayGainAf,
        if (_audioEnhancement.mpvFallbackFilterChain.isNotEmpty) _audioEnhancement.mpvFallbackFilterChain,
      ];
      try {
        await nativePlayer.setProperty('af', fallbackParts.join(','));
      } catch (_) {}
    }
  }

  @override
  Future<void> setAudioEnhancement(AudioEnhancementState enhancement) async {
    _audioEnhancement = enhancement;
    await _applyAudioFilterChain();
  }

  @override
  Future<void> setAudioOnlyMode(bool enabled) async {
    _audioOnlyMode = enabled;
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return;
    try {
      await (platform as dynamic).setProperty('vid', enabled ? 'no' : 'auto');
    } catch (_) {}
  }

  @override
  Future<void> setVideoPictureSettings(VideoPictureSettings settings) async {
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return;
    final native = platform as dynamic;
    final props = <String, String>{
      'brightness': '${settings.brightness}',
      'contrast': '${settings.contrast}',
      'saturation': '${settings.saturation}',
      'gamma': '${settings.gamma}',
      'hue': '${settings.hue}',
      'deband': settings.deband ? 'yes' : 'no',
      'deinterlace': settings.deinterlace ? 'yes' : 'auto',
    };
    for (final entry in props.entries) {
      try {
        await native.setProperty(entry.key, entry.value);
      } catch (_) {}
    }
  }

  @override
  Future<void> setAbLoop(Duration? start, Duration? end) async {
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return;
    final native = platform as dynamic;
    try {
      await native.setProperty('ab-loop-a', start != null ? '${start.inMilliseconds / 1000}' : 'no');
      await native.setProperty('ab-loop-b', end != null ? '${end.inMilliseconds / 1000}' : 'no');
    } catch (_) {}
  }

  Future<String?> _readNativeProp(dynamic nativePlayer, String property) async {
    try {
      final value = await nativePlayer.getProperty(property);
      if (value == null) return null;
      final str = value.toString().trim();
      return str.isEmpty ? null : str;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PlaybackTelemetry?> getPlaybackTelemetry() async {
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return null;
    final native = platform as dynamic;

    final values = await Future.wait<String?>([
      _readNativeProp(native, 'video-codec-name'),
      _readNativeProp(native, 'video-params/w'),
      _readNativeProp(native, 'video-params/h'),
      _readNativeProp(native, 'video-params/pixelformat'),
      _readNativeProp(native, 'video-params/gamma'),
      _readNativeProp(native, 'video-params/primaries'),
      _readNativeProp(native, 'hwdec-current'),
      _readNativeProp(native, 'estimated-vf-fps'),
      _readNativeProp(native, 'container-fps'),
      _readNativeProp(native, 'frame-drop-count'),
      _readNativeProp(native, 'video-bitrate'),
      _readNativeProp(native, 'audio-codec-name'),
      _readNativeProp(native, 'audio-params/channel-count'),
      _readNativeProp(native, 'audio-params/samplerate'),
      _readNativeProp(native, 'audio-bitrate'),
      _readNativeProp(native, 'avsync'),
      _readNativeProp(native, 'demuxer-cache-duration'),
    ]);

    double? parseDouble(String? v) => v == null ? null : double.tryParse(v);
    int? parseInt(String? v) => v == null ? null : int.tryParse(v) ?? double.tryParse(v)?.round();

    return PlaybackTelemetry(
      videoCodec: values[0],
      videoWidth: parseInt(values[1]),
      videoHeight: parseInt(values[2]),
      pixelFormat: values[3],
      colorGamma: values[4],
      colorPrimaries: values[5],
      hwdec: values[6],
      fps: parseDouble(values[7]) ?? parseDouble(values[8]),
      droppedFrames: parseInt(values[9]),
      videoBitrate: parseDouble(values[10]),
      audioCodec: values[11],
      audioChannels: parseInt(values[12]),
      audioSampleRate: parseInt(values[13]),
      audioBitrate: parseDouble(values[14]),
      avSyncSeconds: parseDouble(values[15]),
      cacheSeconds: parseDouble(values[16]),
    );
  }

  Future<void> setStartPosition(Duration position) async {
    if (_player?.platform is mpv.NativePlayer) {
      await (_player?.platform as dynamic).setProperty(
        'start',
        '${position.inMilliseconds / 1000}',
      );
    }
  }

  void _finishedLoading() {
    if (_loadCompleter?.isCompleted == false) {
      _loadCompleter?.complete();
    }
    _retryTimer?.cancel();
    _retryTimer = null;
    _loadBufferingSub?.cancel();
    _loadBufferingSub = null;
    _loadDurationSub?.cancel();
    _loadDurationSub = null;
  }

  @override
  Future<void> open(BuildContext context) async => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (context) => const video_screen.VideoPlayer(),
        ),
      );

  List<mpv.SubtitleTrack> get subTracks => _player?.state.tracks.subtitle ?? [];
  mpv.SubtitleTrack get subtitleTrack => _player?.state.track.subtitle ?? mpv.SubtitleTrack.no();

  List<mpv.AudioTrack> get audioTracks => _player?.state.tracks.audio ?? [];
  mpv.AudioTrack get audioTrack => _player?.state.track.audio ?? mpv.AudioTrack.no();

  void _startPlaybackFade(bool fadingIn) {
    final player = _player;
    if (player == null) return;

    _fadeTimer?.cancel();
    _fadeTimer = null;

    if (!_settings.enablePlayPauseFade) {
      if (fadingIn) {
        player.setVolume(_preferredVolume);
        player.play();
      } else {
        player.pause();
      }
      return;
    }

    const stepMs = 16;
    final steps = math.max(1, playPauseFadeDuration.inMilliseconds ~/ stepMs);
    final stepSize = _preferredVolume / steps;
    var currentVolume = player.state.volume.clamp(0.0, _preferredVolume);

    if (fadingIn) player.play();

    _fadeTimer = Timer.periodic(const Duration(milliseconds: stepMs), (timer) {
      final p = _player;
      if (p == null) {
        timer.cancel();
        return;
      }
      if (fadingIn) {
        currentVolume = (currentVolume + stepSize).clamp(0.0, _preferredVolume);
        p.setVolume(currentVolume);
        if (currentVolume >= _preferredVolume) timer.cancel();
      } else {
        currentVolume = (currentVolume - stepSize).clamp(0.0, 100.0);
        p.setVolume(currentVolume);
        if (currentVolume <= 0.0) {
          timer.cancel();
          p.pause();
        }
      }
    });
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    _musicPaused = true;
    setState(lastState.update(playing: false));
    // Keep AVAudioSession active on iOS while paused so an active PiP session
    // isn't torn down or prevented from resuming.
    if (kIsWeb || !Platform.isIOS) {
      unawaited(_audioSession?.setActive(false));
    }
    _startPlaybackFade(false);
  }

  @override
  Future<void> play() async {
    _musicPaused = false;
    _fadeMultiplier = 1.0;
    setState(lastState.update(playing: true));
    unawaited(_audioSession?.setActive(true));
    _startPlaybackFade(true);
  }

  @override
  Future<void> playOrPause() async {
    if (lastState.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async => _player?.seek(position);

  // mpv parses tracks asynchronously after open(); at playback start the list is still empty, so a
  // positional lookup would miss and leave mpv on its own default pick. Wait (capped) for [index].
  Future<void> _awaitTrack(int index, int Function(mpv.Tracks) count) async {
    final player = _player;
    if (player == null || index < 0 || count(player.state.tracks) > index + 2) return;
    await player.stream.tracks
        .firstWhere(
          (tracks) => count(tracks) > index + 2,
          orElse: () => player.state.tracks,
        )
        .timeout(const Duration(seconds: 5), onTimeout: () => player.state.tracks);
  }

  @override
  Future<int> setAudioTrack(AudioStreamModel? model, PlaybackModel playbackModel) async {
    final wantedAudioStream = model ?? playbackModel.defaultAudioStream;
    if (wantedAudioStream == null) return -1;
    if (wantedAudioStream.index == AudioStreamModel.no().index) {
      await _player?.setAudioTrack(mpv.AudioTrack.no());
    } else {
      final index = playbackModel.audioStreams?.skip(1).toList().indexWhere((e) => e.index == wantedAudioStream.index) ?? -1;
      if (index < 0) return wantedAudioStream.index;
      await _awaitTrack(index, (tracks) => tracks.audio.length);
      final internalTracks = audioTracks.skip(2).toList();
      final audioTrack = internalTracks.elementAtOrNull(index);
      if (audioTrack != null) {
        await _player?.setAudioTrack(audioTrack);
      }
    }
    return wantedAudioStream.index;
  }

  @override
  Future<void> setSpeed(double speed) async => _player?.setRate(speed);

  @override
  Future<int> setSubtitleTrack(SubStreamModel? model, PlaybackModel playbackModel) async {
    if (_player == null) return -1;
    final wantedSubtitle = model ?? playbackModel.defaultSubStream;
    if (wantedSubtitle == null || wantedSubtitle.index == SubStreamModel.no().index) {
      await _player?.setSubtitleTrack(mpv.SubtitleTrack.no());
      return -1;
    }
    if (wantedSubtitle.isExternal && wantedSubtitle.url != null) {
      await _player?.setSubtitleTrack(mpv.SubtitleTrack.uri(wantedSubtitle.url!));
      return wantedSubtitle.index;
    }
    final index = playbackModel.subStreams?.skip(1).toList().indexWhere((element) => element.id == wantedSubtitle.id) ?? -1;
    if (index < 0) return wantedSubtitle.index;
    await _awaitTrack(index, (tracks) => tracks.subtitle.length);
    final internalTrack = subTracks.skip(2).toList();
    final subTrack = internalTrack.elementAtOrNull(index);
    if (subTrack != null) {
      await _player?.setSubtitleTrack(subTrack);
    }
    return wantedSubtitle.index;
  }

  @override
  Future<void> addToPlaylist(String url) async => _player?.add(mpv.Media(url));

  @override
  Future<void> removeFromPlaylist(int index) async => _player?.remove(index);

  @override
  Future<void> playerNext() async => _player?.next();

  @override
  Future<void> playerPrevious() async => _player?.previous();

  @override
  Stream<int> get playlistIndexStream => _playlistIndexController.stream;

  int get playlistIndex => _player?.state.playlist.index ?? 0;

  @override
  Future<void> stop() async {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _fadeMultiplier = 1.0;
    _crossfadeGeneration++;
    _cancelPendingLoad();
    if (_subtitleOffset != Duration.zero) {
      unawaited(setSubtitleOffset(Duration.zero));
    }
    if (_audioDelay != Duration.zero) {
      unawaited(setAudioDelay(Duration.zero));
    }
    if (_secondarySubActive) {
      unawaited(_clearSecondarySubtitle());
    }
    if (_audioOnlyMode) {
      unawaited(setAudioOnlyMode(false));
    }
    unawaited(setAbLoop(null, null));
    unawaited(_audioSession?.setActive(false));
    return _player?.stop();
  }

  @override
  Future<Uint8List?> takeScreenshot() async {
    return _player?.screenshot(format: "image/png", includeLibassSubtitles: true);
  }

  @override
  Widget? videoWidget(Key key, BoxFit fit) {
    final controller = _controller;
    if (controller == null) return null;

    Widget video({bool pauseInBackground = true}) => Video(
          key: key,
          controller: controller,
          wakelock: false,
          fill: Colors.transparent,
          fit: fit,
          pauseUponEnteringBackgroundMode: pauseInBackground,
          subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
          controls: NoVideoControls,
        );

    if (kIsWeb || !Platform.isIOS) return video();
    return Consumer(builder: (context, ref, _) {
      final autoPip = ref.watch(videoPlayerSettingsProvider.select((v) => v.enablePictureInPicture));
      final inPip = ref.watch(pipStateProvider).asData?.value ?? false;
      return video(pauseInBackground: !autoPip && !inPip);
    });
  }

  @override
  Widget? subtitles(
    bool showOverlay, {
    GlobalKey? controlsKey,
  }) =>
      _controller != null
          ? _VideoSubtitles(
              controller: _controller!,
              showOverlay: showOverlay,
              controlsKey: controlsKey,
              internalRenderer: _internalSubtitleRenderer,
            )
          : null;

  @visibleForTesting
  static bool needsNativeSubtitles(String codec, {required bool useLibass}) {
    final value = codec.toLowerCase();
    // Bitmap tracks have no text cues for the Flutter subtitle overlay.
    return const ['pgs', 'dvd', 'vobsub', 'dvb', 'xsub'].any(value.contains) ||
        (useLibass && (value == 'ass' || value == 'ssa'));
  }

  Future<void> _syncSubtitleRendererVisibility() async {
    final platform = _player?.platform;
    if (platform is! mpv.NativePlayer) return;
    _internalSubtitleRenderer.value = _forceInternalSubtitles ||
        _secondarySubActive ||
        needsNativeSubtitles(_currentSubCodec, useLibass: _settings.useLibass);
    try {
      await (platform as dynamic).setProperty('sub-visibility', _internalSubtitleRenderer.value ? 'yes' : 'no');
    } catch (_) {}
  }

  Future<void> _clearSecondarySubtitle() async {
    _secondarySubActive = false;
    final platform = _player?.platform;
    if (platform is mpv.NativePlayer) {
      try {
        await (platform as dynamic).setProperty('secondary-sid', 'no');
      } catch (_) {}
    }
    await _syncSubtitleRendererVisibility();
  }

  @override
  Future<void> setSecondarySubtitleTrack(SubStreamModel? model, PlaybackModel playbackModel) async {
    final platform = _player?.platform;
    if (_player == null || platform is! mpv.NativePlayer) return;
    final native = platform as dynamic;

    if (model == null || model.index == SubStreamModel.no().index) {
      await _clearSecondarySubtitle();
      return;
    }

    String? targetSid;
    if (model.isExternal && model.url != null) {
      final beforeIds = subTracks.map((t) => t.id).toSet();
      try {
        await native.command(['sub-add', model.url!, 'auto']);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      } catch (_) {}
      final added = subTracks.where((t) => !beforeIds.contains(t.id)).lastOrNull;
      targetSid = added?.id;
    } else {
      final index =
          playbackModel.subStreams?.skip(1).toList().indexWhere((element) => element.id == model.id) ?? -1;
      if (index >= 0) {
        await _awaitTrack(index, (tracks) => tracks.subtitle.length);
        targetSid = subTracks.skip(2).toList().elementAtOrNull(index)?.id;
      }
    }

    if (targetSid == null || targetSid.isEmpty) return;

    try {
      await native.setProperty('secondary-sub-visibility', 'yes');
      await native.setProperty('secondary-sid', targetSid);
      _secondarySubActive = true;
      await _syncSubtitleRendererVisibility();
    } catch (_) {}
  }

  @override
  Future<void> setForceInternalSubtitles(bool force) async {
    if (_forceInternalSubtitles == force) return;
    _forceInternalSubtitles = force;
    await _syncSubtitleRendererVisibility();
  }

  @override
  Future<void> shiftSubtitleOffset(Duration offset) async {
    await setSubtitleOffset(_subtitleOffset + offset);
  }

  @override
  Future<void> setSubtitleOffset(Duration offset) async {
    _subtitleOffset = offset;
    if (_player?.platform is! mpv.NativePlayer) return;
    final nativePlayer = _player!.platform as dynamic;
    try {
      await nativePlayer.setProperty('sub-delay', (_subtitleOffset.inMilliseconds / 1000).toStringAsFixed(3));
    } catch (_) {}
  }

  @override
  Future<void> setAudioDelay(Duration offset) async {
    _audioDelay = offset;
    if (_player?.platform is! mpv.NativePlayer) return;
    final nativePlayer = _player!.platform as dynamic;
    try {
      await nativePlayer.setProperty('audio-delay', (_audioDelay.inMilliseconds / 1000).toStringAsFixed(3));
    } catch (_) {}
  }

  @override
  Future<void> setVolume(double volume) async {
    _fadeTimer?.cancel();
    _preferredVolume = volume.clamp(0.0, 100.0);
    await _player?.setVolume(_preferredVolume * _fadeMultiplier);
  }

  @override
  Future<void> setTemporaryFadeMultiplier(double multiplier) async {
    _fadeMultiplier = multiplier.clamp(0.0, 1.0);
    await _player?.setVolume(_preferredVolume * _fadeMultiplier);
  }

  @override
  Future<void> loop(bool loop) => setLoopFile(loop);
}

class _VideoSubtitles extends ConsumerStatefulWidget {
  final VideoController controller;
  final bool showOverlay;
  final GlobalKey? controlsKey;
  final ValueListenable<bool> internalRenderer;

  const _VideoSubtitles({
    required this.controller,
    required this.internalRenderer,
    this.showOverlay = false,
    this.controlsKey,
  });

  @override
  _VideoSubtitlesState createState() => _VideoSubtitlesState();
}

class _VideoSubtitlesState extends ConsumerState<_VideoSubtitles> {
  late List<String> subtitle;
  String _cachedSubtitleText = '';
  List<String>? _lastSubtitleList;
  StreamSubscription<List<String>>? subscription;

  double? _cachedMenuHeight;

  @override
  void initState() {
    super.initState();
    subtitle = widget.controller.player.state.subtitle;
    widget.internalRenderer.addListener(_onRendererChanged);
    subscription = widget.controller.player.stream.subtitle.listen((value) {
      if (mounted) {
        setState(() {
          subtitle = value;
          _lastSubtitleList = null;
        });
      }
    });
  }

  void _onRendererChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _VideoSubtitles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.internalRenderer != widget.internalRenderer) {
      oldWidget.internalRenderer.removeListener(_onRendererChanged);
      widget.internalRenderer.addListener(_onRendererChanged);
    }
    if (oldWidget.controller != widget.controller) {
      subscription?.cancel();
      subtitle = widget.controller.player.state.subtitle;
      _lastSubtitleList = null;
      subscription = widget.controller.player.stream.subtitle.listen((value) {
        if (mounted) {
          setState(() {
            subtitle = value;
            _lastSubtitleList = null;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    subscription?.cancel();
    widget.internalRenderer.removeListener(_onRendererChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _measureMenuHeight();

    final settings = ref.watch(subtitleSettingsProvider);
    final padding = MediaQuery.paddingOf(context);

    if (!const ListEquality().equals(subtitle, _lastSubtitleList)) {
      _lastSubtitleList = List<String>.from(subtitle);
      _cachedSubtitleText = subtitle.where((line) => line.trim().isNotEmpty).map((line) => line.trim()).join('\n');
    }

    final text = _cachedSubtitleText;

    if (text.isEmpty || widget.internalRenderer.value) {
      return const SizedBox.shrink();
    }

    final offset = SubtitlePositionCalculator.calculateOffset(
      settings: settings,
      showOverlay: widget.showOverlay,
      screenHeight: MediaQuery.sizeOf(context).height,
      menuHeight: _cachedMenuHeight,
    );

    return SubtitleText(
      subModel: settings,
      padding: padding,
      offset: offset,
      text: text,
    );
  }

  void _measureMenuHeight() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.controlsKey == null) return;

      final RenderBox? renderBox = widget.controlsKey?.currentContext?.findRenderObject() as RenderBox?;
      final newHeight = renderBox?.size.height;

      if (newHeight != _cachedMenuHeight && newHeight != null) {
        setState(() {
          _cachedMenuHeight = newHeight;
        });
      }
    });
  }
}
