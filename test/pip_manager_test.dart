import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/wrappers/pip_manager.dart';

class _FakePipClient implements PipClient {
  bool supported = true;
  bool autoEnterSupported = true;
  Completer<bool>? pendingAutoSupport;
  bool startResult = true;
  bool setupResult = true;

  final List<PipOptionsSnapshot> setupCalls = [];
  final List<PlaybackStateSnapshot> playbackStateCalls = [];
  int startCount = 0;
  int stopCount = 0;
  int disableAutoEnterCount = 0;
  int disposeCount = 0;
  void Function(bool isInPip)? _observer;
  void Function(bool playing)? _onSetPlaying;
  void Function(Duration delta)? _onSkipByInterval;
  void Function()? _onClosedByUser;

  void emitState(bool isInPip) => _observer?.call(isInPip);
  void emitSetPlaying(bool playing) => _onSetPlaying?.call(playing);
  void emitSkipByInterval(Duration delta) => _onSkipByInterval?.call(delta);
  void emitClosedByUser() => _onClosedByUser?.call();

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> isAutoEnterSupported() async => pendingAutoSupport?.future ?? Future.value(autoEnterSupported);

  @override
  Future<bool> setup({
    required double aspectWidth,
    required double aspectHeight,
    required bool autoEnterEnabled,
  }) async {
    setupCalls.add(PipOptionsSnapshot(aspectWidth, aspectHeight, autoEnterEnabled));
    return setupResult;
  }

  @override
  Future<bool> start() async {
    startCount++;
    return startResult;
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> disableAutoEnter() async {
    disableAutoEnterCount++;
  }

  @override
  Future<void> updatePlaybackState({
    required bool playing,
    required Duration position,
    required Duration duration,
    required double rate,
  }) async {
    playbackStateCalls.add(PlaybackStateSnapshot(playing, position, duration, rate));
  }

  @override
  void registerStateChangedObserver(void Function(bool isInPip) observer) {
    _observer = observer;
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
    disposeCount++;
  }
}

class PipOptionsSnapshot {
  PipOptionsSnapshot(this.width, this.height, this.autoEnter);
  final double width;
  final double height;
  final bool autoEnter;
}

class PlaybackStateSnapshot {
  PlaybackStateSnapshot(this.playing, this.position, this.duration, this.rate);
  final bool playing;
  final Duration position;
  final Duration duration;
  final double rate;
}

void main() {
  test('an old automatic PiP setup cannot re-arm a stopped video', () async {
    final client = _FakePipClient()..pendingAutoSupport = Completer<bool>();
    final manager = PipManager(client: client);
    final setup = manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true);
    await Future<void>.delayed(Duration.zero);
    await manager.disable();
    client.pendingAutoSupport!.complete(true);
    expect(await setup, isFalse);
    expect(client.setupCalls, isEmpty);
    expect(client.stopCount, 1);
    await manager.dispose();
  });

  group('PipManager', () {
    test('enable calls setup with aspect ratio and propagates autoEnter=true', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      await manager.enable(aspectWidth: 1920, aspectHeight: 1080, autoEnter: true);

      expect(fake.setupCalls, hasLength(1));
      expect(fake.setupCalls.single.width, 1920);
      expect(fake.setupCalls.single.height, 1080);
      expect(fake.setupCalls.single.autoEnter, isTrue);
    });

    test('enable with autoEnter=false still sets up aspect but disables auto-enter', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      await manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: false);

      expect(fake.setupCalls, hasLength(1));
      expect(fake.setupCalls.single.autoEnter, isFalse);
    });

    test('enable forces autoEnter=false when client reports auto-enter unsupported', () async {
      final fake = _FakePipClient()..autoEnterSupported = false;
      final manager = PipManager(client: fake);

      await manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true);

      expect(fake.setupCalls.single.autoEnter, isFalse);
    });

    test('enable returns false when isSupported is false and skips setup', () async {
      final fake = _FakePipClient()..supported = false;
      final manager = PipManager(client: fake);

      final result = await manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true);

      expect(result, isFalse);
      expect(fake.setupCalls, isEmpty);
    });

    test('enable reports a native setup failure even when the device supports PiP', () async {
      final manager = PipManager(client: _FakePipClient()..setupResult = false);
      expect(await manager.enable(aspectWidth: 16, aspectHeight: 9, autoEnter: true), isFalse);
    });

    test('enter calls start and returns its result', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      final ok = await manager.enter();

      expect(ok, isTrue);
      expect(fake.startCount, 1);
    });

    test('enter returns false when isSupported is false', () async {
      final fake = _FakePipClient()..supported = false;
      final manager = PipManager(client: fake);

      final ok = await manager.enter();

      expect(ok, isFalse);
      expect(fake.startCount, 0);
    });

    test('disable turns off auto-enter and stops any active PiP', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      await manager.disable();

      expect(fake.disableAutoEnterCount, 1);
      expect(fake.stopCount, 1);
    });

    test('updatePlaybackState forwards state when supported', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      await manager.updatePlaybackState(
        playing: true,
        position: const Duration(seconds: 42),
        duration: const Duration(minutes: 30),
        rate: 1.25,
      );

      expect(fake.playbackStateCalls, hasLength(1));
      expect(fake.playbackStateCalls.single.playing, isTrue);
      expect(fake.playbackStateCalls.single.position, const Duration(seconds: 42));
      expect(fake.playbackStateCalls.single.duration, const Duration(minutes: 30));
      expect(fake.playbackStateCalls.single.rate, 1.25);
    });

    test('control callbacks are forwarded from client', () {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);
      bool? lastPlaying;
      Duration? lastSkip;
      var closedCount = 0;

      manager.setControlCallbacks(
        onSetPlaying: (playing) => lastPlaying = playing,
        onSkipByInterval: (delta) => lastSkip = delta,
        onClosedByUser: () => closedCount++,
      );

      fake.emitSetPlaying(false);
      fake.emitSkipByInterval(const Duration(seconds: 15));
      fake.emitClosedByUser();

      expect(lastPlaying, isFalse);
      expect(lastSkip, const Duration(seconds: 15));
      expect(closedCount, 1);
    });

    test('isInPip stream emits values from the observer', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);
      final emitted = <bool>[];
      final sub = manager.isInPip.listen(emitted.add);

      fake.emitState(true);
      fake.emitState(false);
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [true, false]);
      await sub.cancel();
      await manager.dispose();
    });

    test('dispose closes the stream and calls client.dispose', () async {
      final fake = _FakePipClient();
      final manager = PipManager(client: fake);

      await manager.dispose();

      expect(fake.disposeCount, 1);
      final emitted = <bool>[];
      final sub = manager.isInPip.listen(emitted.add);
      await Future<void>.delayed(Duration.zero);
      expect(emitted, isEmpty);
      await sub.cancel();
    });
  });
}
