import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pip/pip.dart';

bool get pipPlatformSupported {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;
}

abstract class PipClient {
  Future<bool> isSupported();
  Future<bool> isAutoEnterSupported();
  Future<bool> setup({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnterEnabled,
  });

  // stop() only exits an active session; this re-runs setup with auto-enter off.
  Future<void> disableAutoEnter();
  Future<bool> start();
  Future<void> stop();
  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {}
  void registerStateChangedObserver(void Function(bool isInPip) observer);
  void registerControlCallbacks({
    void Function(bool playing)? onSetPlaying,
    void Function(Duration delta)? onSkipByInterval,
    void Function()? onClosedByUser,
  }) {}
  Future<void> dispose();
}

class _AndroidPipClient implements PipClient {
  _AndroidPipClient() : _pip = Pip();

  final Pip _pip;
  bool _observerRegistered = false;

  @override
  Future<bool> isSupported() async {
    if (!pipPlatformSupported) return false;
    return _pip.isSupported();
  }

  @override
  Future<bool> isAutoEnterSupported() => _pip.isAutoEnterSupported();

  @override
  Future<bool> setup({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnterEnabled,
  }) async {
    return _pip.setup(PipOptions(
      autoEnterEnabled: autoEnterEnabled,
      aspectRatioX: aspectWidth.toInt(),
      aspectRatioY: aspectHeight.toInt(),
    ));
  }

  @override
  Future<void> disableAutoEnter() async {
    await _pip.setup(const PipOptions(autoEnterEnabled: false));
  }

  @override
  Future<bool> start() => _pip.start();

  @override
  Future<void> stop() => _pip.stop();

  @override
  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {}

  @override
  void registerStateChangedObserver(void Function(bool isInPip) observer) {
    final wrapped = PipStateChangedObserver(
      onPipStateChanged: (state, error) {
        observer(state == PipState.pipStateStarted);
      },
    );
    _pip.registerStateChangedObserver(wrapped);
    _observerRegistered = true;
  }

  @override
  void registerControlCallbacks({
    void Function(bool playing)? onSetPlaying,
    void Function(Duration delta)? onSkipByInterval,
    void Function()? onClosedByUser,
  }) {}

  @override
  Future<void> dispose() async {
    if (_observerRegistered) {
      await _pip.unregisterStateChangedObserver();
      _observerRegistered = false;
    }
    await _pip.dispose();
  }
}

class _IosPipClient implements PipClient {
  _IosPipClient() {
    _activeClient = this;
    _channel.setMethodCallHandler(_handleMethodCall);
  }

  static const MethodChannel _channel = MethodChannel('com.alexmercerind/media_kit_video_pip');
  static _IosPipClient? _activeClient;

  void Function(bool isInPip)? _stateObserver;
  void Function(bool playing)? _onSetPlaying;
  void Function(Duration delta)? _onSkipByInterval;
  void Function()? _onClosedByUser;

  Future<void> _handleMethodCall(MethodCall call) async {
    final args = call.arguments is Map ? Map<Object?, Object?>.from(call.arguments as Map) : null;
    switch (call.method) {
      case 'stateChanged':
        final state = args?['state'] as String?;
        if (state == 'started') {
          _stateObserver?.call(true);
        } else if (state == 'stopped' || state == 'failed') {
          _stateObserver?.call(false);
        }
        break;
      case 'setPlaying':
        final playing = args?['playing'] as bool?;
        if (playing != null) {
          _onSetPlaying?.call(playing);
        }
        break;
      case 'skipByInterval':
        final seconds = (args?['seconds'] as num?)?.toDouble();
        if (seconds != null && seconds.isFinite) {
          _onSkipByInterval?.call(Duration(milliseconds: (seconds * 1000).round()));
        }
        break;
      case 'closedByUser':
        _onClosedByUser?.call();
        break;
    }
  }

  @override
  Future<bool> isSupported() async {
    if (!pipPlatformSupported) return false;
    return await _channel.invokeMethod<bool>('isSupported') ?? false;
  }

  @override
  Future<bool> isAutoEnterSupported() async {
    if (!pipPlatformSupported) return false;
    return await _channel.invokeMethod<bool>('isAutoEnterSupported') ?? false;
  }

  @override
  Future<bool> setup({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnterEnabled,
  }) async {
    return await _channel.invokeMethod<bool>('setup', <String, Object>{
      'aspectWidth': aspectWidth,
      'aspectHeight': aspectHeight,
      'autoEnterEnabled': autoEnterEnabled,
    }) ?? false;
  }

  @override
  Future<void> disableAutoEnter() async {
    await _channel.invokeMethod<void>('disableAutoEnter');
  }

  @override
  Future<bool> start() async {
    return await _channel.invokeMethod<bool>('start') ?? false;
  }

  @override
  Future<void> stop() async {
    await _channel.invokeMethod<void>('stop');
  }

  @override
  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {
    await _channel.invokeMethod<void>('updatePlaybackState', <String, Object>{
      'playing': playing,
      'positionSeconds': position.inMilliseconds / 1000.0,
      'durationSeconds': duration.inMilliseconds / 1000.0,
      'rate': rate,
    });
  }

  @override
  void registerStateChangedObserver(void Function(bool isInPip) observer) {
    _stateObserver = observer;
  }

  @override
  void registerControlCallbacks({
    void Function(bool playing)? onSetPlaying,
    void Function(Duration delta)? onSkipByInterval,
    void Function()? onClosedByUser,
  }) {
    _onSetPlaying = onSetPlaying;
    _onSkipByInterval = onSkipByInterval;
    _onClosedByUser = onClosedByUser;
  }

  @override
  Future<void> dispose() async {
    _stateObserver = null;
    _onSetPlaying = null;
    _onSkipByInterval = null;
    _onClosedByUser = null;
    if (identical(_activeClient, this)) {
      _activeClient = null;
      _channel.setMethodCallHandler(null);
    }
    try {
      await _channel.invokeMethod<void>('dispose');
    } catch (_) {}
  }
}

PipClient _createDefaultClient() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
    return _IosPipClient();
  }
  return _AndroidPipClient();
}

// Only file that imports `package:pip` — everything else depends on PipManager.
class PipManager {
  PipManager({PipClient? client}) : _client = client ?? _createDefaultClient() {
    _client.registerStateChangedObserver(_onStateChanged);
  }

  final PipClient _client;
  final StreamController<bool> _stateController = StreamController<bool>.broadcast();

  int _configurationVersion = 0;
  bool _supportCached = false;
  bool _supportChecked = false;

  Stream<bool> get isInPip => _stateController.stream;

  void setControlCallbacks({
    void Function(bool playing)? onSetPlaying,
    void Function(Duration delta)? onSkipByInterval,
    void Function()? onClosedByUser,
  }) {
    _client.registerControlCallbacks(
      onSetPlaying: onSetPlaying,
      onSkipByInterval: onSkipByInterval,
      onClosedByUser: onClosedByUser,
    );
  }

  // Always sets up aspect so manual enter() works; autoEnter gates the
  // OS auto-enter-on-background behavior independently.
  Future<bool> enable({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnter,
  }) async {
    final version = ++_configurationVersion;
    if (!await _ensureSupported() || version != _configurationVersion) return false;
    bool autoEnterSupported = false;
    if (autoEnter) {
      try {
        autoEnterSupported = await _client.isAutoEnterSupported();
      } catch (_) {
        autoEnterSupported = false;
      }
    }
    final autoEnterAllowed = autoEnter && autoEnterSupported;
    if (version != _configurationVersion) return false;
    return _client.setup(
      aspectWidth: aspectWidth,
      aspectHeight: aspectHeight,
      autoEnterEnabled: autoEnterAllowed,
    );
  }

  Future<void> disable() async {
    final version = ++_configurationVersion;
    if (!await _ensureSupported() || version != _configurationVersion) return;
    await _client.disableAutoEnter();
    if (version == _configurationVersion) await _client.stop();
  }

  Future<bool> enter() async {
    if (!await _ensureSupported()) return false;
    return _client.start();
  }

  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {
    if (!await _ensureSupported()) return;
    await _client.updatePlaybackState(
      playing: playing,
      position: position,
      duration: duration,
      rate: rate,
    );
  }

  Future<void> dispose() async {
    ++_configurationVersion;
    await _client.dispose();
    await _stateController.close();
  }

  Future<bool> _ensureSupported() async {
    if (_supportChecked) return _supportCached;
    try {
      _supportCached = await _client.isSupported();
    } catch (_) {
      _supportCached = false;
    }
    _supportChecked = true;
    return _supportCached;
  }

  void _onStateChanged(bool isInPip) {
    if (!_stateController.isClosed) {
      _stateController.add(isInPip);
    }
  }
}
