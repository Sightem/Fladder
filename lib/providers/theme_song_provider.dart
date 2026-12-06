import 'dart:async';
import 'dart:developer';

import 'package:material_ui/material_ui.dart';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:media_kit/media_kit.dart' as mpv;

import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

/// Route observer used by [ThemeSongScope] to pause/stop theme music whenever
/// a new [PageRoute] is pushed on top of a detail screen.
final RouteObserver<PageRoute<dynamic>> themeSongRouteObserver = RouteObserver<PageRoute<dynamic>>();

/// Opt-in preference controlling whether show theme songs auto-play on detail pages.
final themeSongsEnabledProvider = StateNotifierProvider<ThemeSongsEnabledNotifier, bool>((ref) {
  return ThemeSongsEnabledNotifier(ref);
});

class ThemeSongsEnabledNotifier extends StateNotifier<bool> {
  static const String prefsKey = 'themeSongsEnabled';

  ThemeSongsEnabledNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static bool _loadInitial(Ref ref) {
    try {
      return ref.read(sharedPreferencesProvider).getBool(prefsKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  void setEnabled(bool enabled) {
    if (state == enabled) return;
    state = enabled;
    try {
      ref.read(sharedPreferencesProvider).setBool(prefsKey, enabled);
    } catch (_) {}
  }
}

/// Persisted theme song playback volume in `[0.05, 1.0]`, defaulting to `0.30`.
final themeSongVolumeProvider = StateNotifierProvider<ThemeSongVolumeNotifier, double>((ref) {
  return ThemeSongVolumeNotifier(ref);
});

class ThemeSongVolumeNotifier extends StateNotifier<double> {
  static const String prefsKey = 'themeSongVolume';
  static const double defaultVolume = 0.30;
  static const double minVolume = 0.05;
  static const double maxVolume = 1.0;

  ThemeSongVolumeNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static double normalizeVolume(double value) => value.clamp(minVolume, maxVolume).toDouble();

  static double _loadInitial(Ref ref) {
    try {
      final stored = ref.read(sharedPreferencesProvider).getDouble(prefsKey);
      return stored != null ? normalizeVolume(stored) : defaultVolume;
    } catch (_) {
      return defaultVolume;
    }
  }

  void setVolume(double volume) {
    final normalized = normalizeVolume(volume);
    if (state == normalized) return;
    state = normalized;
    try {
      ref.read(sharedPreferencesProvider).setDouble(prefsKey, normalized);
    } catch (_) {}
  }
}

/// Builds the direct Jellyfin audio stream URL for a theme song.
String? buildThemeSongStreamUrl({
  required String baseUrl,
  required String songId,
  String? mediaSourceId,
  String? token,
}) {
  if (songId.isEmpty) return null;
  final effectiveToken = token != null && token.isNotEmpty ? token : null;
  final effectiveMediaSourceId = mediaSourceId != null && mediaSourceId.isNotEmpty ? mediaSourceId : null;
  return buildServerUriFromBase(
    baseUrl,
    pathSegments: <String>['Audio', songId, 'stream'],
    queryParameters: <String, String?>{
      'Static': 'true',
      'mediaSourceId': ?effectiveMediaSourceId,
      'api_key': ?effectiveToken,
    },
  )?.toString();
}

/// Lightweight audio backend abstraction for [ThemeSongPlayer] to enable
/// deterministic unit testing without native libmpv dependencies.
abstract class ThemeSongBackend {
  Future<void> open(
    String url, {
    required Map<String, String> headers,
    required double initialVolume,
  });

  Future<void> setVolume(double volume);

  Future<void> stopAndDispose();
}

class MediaKitThemeSongBackend implements ThemeSongBackend {
  mpv.Player? _player;
  bool _disposed = false;

  @override
  Future<void> open(
    String url, {
    required Map<String, String> headers,
    required double initialVolume,
  }) async {
    if (_disposed) return;
    mpv.MediaKit.ensureInitialized();
    final player = mpv.Player(
      configuration: const mpv.PlayerConfiguration(
        title: 'nl.jknaapen.fladder.theme_song',
        libass: false,
        iosManageAudioSession: false,
        logLevel: mpv.MPVLogLevel.error,
      ),
    );
    _player = player;

    if (player.platform is mpv.NativePlayer) {
      final native = player.platform as dynamic;
      await native.setProperty('vid', 'no');
      await native.setProperty('cache', 'yes');
    }

    if (_disposed) {
      await player.dispose();
      _player = null;
      return;
    }

    await player.setVolume(initialVolume.clamp(0.0, 100.0).toDouble());
    await player.setPlaylistMode(mpv.PlaylistMode.single);
    await player.open(
      mpv.Media(url, httpHeaders: headers),
      play: true,
    );

    if (_disposed) {
      await player.stop();
      await player.dispose();
      _player = null;
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    final player = _player;
    if (_disposed || player == null) return;
    await player.setVolume(volume.clamp(0.0, 100.0).toDouble());
  }

  @override
  Future<void> stopAndDispose() async {
    _disposed = true;
    final player = _player;
    _player = null;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    try {
      await player.dispose();
    } catch (_) {}
  }
}

class ThemeSongState {
  final String? activeItemId;
  final bool isPlaying;

  const ThemeSongState({
    this.activeItemId,
    this.isPlaying = false,
  });

  ThemeSongState copyWith({
    String? activeItemId,
    bool? isPlaying,
  }) {
    return ThemeSongState(
      activeItemId: activeItemId ?? this.activeItemId,
      isPlaying: isPlaying ?? this.isPlaying,
    );
  }
}

final themeSongPlayerProvider = StateNotifierProvider<ThemeSongPlayer, ThemeSongState>((ref) {
  return ThemeSongPlayer(ref);
});

/// Plays Jellyfin show theme songs quietly in the background on detail pages
/// without interfering with main video or music playback.
class ThemeSongPlayer extends StateNotifier<ThemeSongState> {
  ThemeSongPlayer(
    this.ref, {
    ThemeSongBackend Function()? backendFactory,
  })  : _backendFactory = backendFactory ?? MediaKitThemeSongBackend.new,
        super(const ThemeSongState()) {
    ref.listen<bool>(themeSongsEnabledProvider, (_, enabled) {
      if (!enabled) {
        unawaited(stopImmediate());
      }
    });
    ref.listen<double>(themeSongVolumeProvider, (_, volume) {
      if (_backend != null && state.isPlaying && _fadeOutTimer == null) {
        _fadeInTimer?.cancel();
        _fadeInTimer = null;
        _currentVolume = _toMpvVolume(volume);
        unawaited(_backend?.setVolume(_currentVolume));
      }
    });
    ref.listen<MediaPlaybackModel>(mediaPlaybackProvider, (_, playback) {
      if (playback.state != VideoPlayerState.disposed || playback.playing) {
        unawaited(stopImmediate());
      }
    });
    ref.listen<Object?>(playBackModel, (_, model) {
      if (model != null) {
        unawaited(stopImmediate());
      }
    });
  }

  final Ref ref;
  final ThemeSongBackend Function() _backendFactory;

  ThemeSongBackend? _backend;
  ThemeSongBackend? _fadingOutBackend;
  Object? _activeOwner;
  Timer? _fadeInTimer;
  Timer? _fadeOutTimer;
  int _operationId = 0;
  double _currentVolume = 0.0;

  bool get _isMainPlayerActive {
    final model = ref.read(playBackModel);
    final playback = ref.read(mediaPlaybackProvider);
    return model != null || playback.state != VideoPlayerState.disposed || playback.playing;
  }

  static double _toMpvVolume(double normalizedVolume) => (normalizedVolume * 100.0).clamp(0.0, 100.0).toDouble();

  /// Fetches and starts playing the theme song for [itemId] (or [fallbackSeriesId])
  /// with a gentle fade-in if opt-in theme songs are enabled and main playback is idle.
  Future<void> playForItem(
    String itemId, {
    String? fallbackSeriesId,
    required Object owner,
  }) async {
    final opId = ++_operationId;
    _activeOwner = owner;

    if (!ref.read(themeSongsEnabledProvider) || ref.read(offlineStateProvider) || _isMainPlayerActive) {
      await stopImmediate();
      return;
    }

    if (state.isPlaying && state.activeItemId == itemId && _backend != null) {
      return;
    }

    await _stopActiveBackend(fadeOut: false);

    final serverUrl = ref.read(serverUrlProvider);
    if (serverUrl == null || serverUrl.isEmpty) return;

    try {
      final api = ref.read(jellyApiProvider);
      var response = await api.itemsItemIdThemeSongsGet(itemId: itemId, inheritFromParent: true);
      var items = response.body?.items;
      if ((items == null || items.isEmpty) &&
          fallbackSeriesId != null &&
          fallbackSeriesId.isNotEmpty &&
          fallbackSeriesId != itemId) {
        response = await api.itemsItemIdThemeSongsGet(itemId: fallbackSeriesId, inheritFromParent: true);
        items = response.body?.items;
      }

      if (opId != _operationId ||
          _activeOwner != owner ||
          !ref.read(themeSongsEnabledProvider) ||
          _isMainPlayerActive) {
        return;
      }

      final song = items?.firstOrNull;
      final mediaSourceId = song?.mediaSources?.firstOrNull?.id;
      final songId = song?.id ?? mediaSourceId;
      if (songId == null || songId.isEmpty) return;

      final streamUrl = buildThemeSongStreamUrl(
        baseUrl: serverUrl,
        songId: songId,
        mediaSourceId: mediaSourceId,
        token: ref.read(userProvider)?.credentials.token,
      );
      if (streamUrl == null || streamUrl.isEmpty) return;

      final headers = ref.read(networkSettingsProvider).customHeaders;
      final backend = _backendFactory();
      _backend = backend;
      _currentVolume = 0.0;

      await backend.open(
        streamUrl,
        headers: headers,
        initialVolume: 0.0,
      );

      if (opId != _operationId ||
          _activeOwner != owner ||
          !ref.read(themeSongsEnabledProvider) ||
          _isMainPlayerActive) {
        await backend.stopAndDispose();
        if (identical(_backend, backend)) {
          _backend = null;
        }
        return;
      }

      state = ThemeSongState(activeItemId: itemId, isPlaying: true);
      _startFadeIn(backend);
    } catch (e) {
      log('Theme song playback skipped for $itemId: $e');
      if (opId == _operationId) {
        await _stopActiveBackend(fadeOut: false);
      }
    }
  }

  /// Stops theme playback only if [owner] is still the active screen scope.
  Future<void> stopForOwner(Object owner, {bool fadeOut = true}) async {
    if (!identical(_activeOwner, owner)) return;
    _activeOwner = null;
    _operationId++;
    await _stopActiveBackend(fadeOut: fadeOut);
  }

  /// Immediately stops and disposes any active theme song playback without fading.
  Future<void> stopImmediate() async {
    _activeOwner = null;
    _operationId++;
    await _stopActiveBackend(fadeOut: false);
  }

  void _startFadeIn(ThemeSongBackend backend) {
    _fadeInTimer?.cancel();
    _fadeInTimer = null;

    const totalSteps = 10;
    var step = 0;
    _fadeInTimer = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      if (!identical(_backend, backend) || !ref.read(themeSongsEnabledProvider) || _isMainPlayerActive) {
        timer.cancel();
        if (identical(_fadeInTimer, timer)) {
          _fadeInTimer = null;
        }
        return;
      }
      step++;
      final target = _toMpvVolume(ref.read(themeSongVolumeProvider));
      final nextVolume = target * (step / totalSteps);
      _currentVolume = nextVolume;
      unawaited(backend.setVolume(nextVolume));
      if (step >= totalSteps) {
        timer.cancel();
        if (identical(_fadeInTimer, timer)) {
          _fadeInTimer = null;
        }
      }
    });
  }

  Future<void> _stopActiveBackend({required bool fadeOut}) async {
    _fadeInTimer?.cancel();
    _fadeInTimer = null;

    if (!fadeOut) {
      _fadeOutTimer?.cancel();
      _fadeOutTimer = null;
      final fading = _fadingOutBackend;
      _fadingOutBackend = null;
      if (fading != null) {
        await fading.stopAndDispose();
      }
    }

    final backend = _backend;
    _backend = null;
    state = const ThemeSongState();

    if (backend == null) return;

    if (!fadeOut || _currentVolume <= 0.5) {
      await backend.stopAndDispose();
      return;
    }

    _fadeOutTimer?.cancel();
    _fadeOutTimer = null;
    final previousFading = _fadingOutBackend;
    _fadingOutBackend = backend;
    if (previousFading != null) {
      unawaited(previousFading.stopAndDispose());
    }

    final startVolume = _currentVolume;
    const totalSteps = 6;
    var step = 0;
    _fadeOutTimer = Timer.periodic(const Duration(milliseconds: 60), (timer) {
      if (!identical(_fadingOutBackend, backend)) {
        timer.cancel();
        return;
      }
      step++;
      final nextVolume = startVolume * (1.0 - (step / totalSteps));
      unawaited(backend.setVolume(nextVolume.clamp(0.0, 100.0)));
      if (step >= totalSteps) {
        timer.cancel();
        if (identical(_fadeOutTimer, timer)) {
          _fadeOutTimer = null;
        }
        _fadingOutBackend = null;
        unawaited(backend.stopAndDispose());
      }
    });
  }

  @override
  void dispose() {
    _operationId++;
    _fadeInTimer?.cancel();
    _fadeInTimer = null;
    _fadeOutTimer?.cancel();
    _fadeOutTimer = null;
    final active = _backend;
    final fading = _fadingOutBackend;
    _backend = null;
    _fadingOutBackend = null;
    if (active != null) {
      unawaited(active.stopAndDispose());
    }
    if (fading != null) {
      unawaited(fading.stopAndDispose());
    }
    super.dispose();
  }
}
