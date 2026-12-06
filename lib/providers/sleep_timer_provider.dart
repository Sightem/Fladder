import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

enum SleepTimerMode { off, duration, endOfItem }

class SleepTimerState {
  final SleepTimerMode mode;
  final Duration remaining;
  final DateTime? endsAt;
  final bool isFadingOut;

  const SleepTimerState({
    required this.mode,
    this.remaining = Duration.zero,
    this.endsAt,
    this.isFadingOut = false,
  });

  const SleepTimerState.off()
      : mode = SleepTimerMode.off,
        remaining = Duration.zero,
        endsAt = null,
        isFadingOut = false;

  bool get isActive => mode != SleepTimerMode.off;

  String get shortLabel {
    switch (mode) {
      case SleepTimerMode.off:
        return '';
      case SleepTimerMode.endOfItem:
        return 'End';
      case SleepTimerMode.duration:
        final totalSeconds = remaining.inSeconds.clamp(0, 86400);
        if (totalSeconds >= 60) {
          final mins = (totalSeconds / 60).ceil();
          return '${mins}m';
        }
        return '${totalSeconds}s';
    }
  }

  String get fullLabel {
    switch (mode) {
      case SleepTimerMode.off:
        return 'Off';
      case SleepTimerMode.endOfItem:
        return 'End of video';
      case SleepTimerMode.duration:
        final totalSeconds = remaining.inSeconds.clamp(0, 86400);
        final hours = totalSeconds ~/ 3600;
        final minutes = (totalSeconds % 3600) ~/ 60;
        final seconds = totalSeconds % 60;
        final mm = minutes.toString().padLeft(2, '0');
        final ss = seconds.toString().padLeft(2, '0');
        if (hours > 0) {
          return '$hours:$mm:$ss';
        }
        return '$mm:$ss';
    }
  }
}

final sleepTimerProvider = StateNotifierProvider<SleepTimerNotifier, SleepTimerState>((ref) {
  return SleepTimerNotifier(ref);
});

class SleepTimerNotifier extends StateNotifier<SleepTimerState> {
  SleepTimerNotifier(this.ref) : super(const SleepTimerState.off());

  final Ref ref;
  Timer? _ticker;
  static const Duration _fadeDuration = Duration(seconds: 10);

  void setDuration(Duration duration) {
    if (duration <= Duration.zero) {
      cancel();
      return;
    }
    _ticker?.cancel();
    unawaited(ref.read(videoPlayerProvider).setTemporaryFadeMultiplier(1.0));
    final endsAt = DateTime.now().add(duration);
    state = SleepTimerState(
      mode: SleepTimerMode.duration,
      remaining: duration,
      endsAt: endsAt,
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void addMinutes(int minutes) {
    if (state.mode != SleepTimerMode.duration || state.endsAt == null) {
      setDuration(Duration(minutes: minutes));
      return;
    }
    final newEndsAt = state.endsAt!.add(Duration(minutes: minutes));
    final newRemaining = newEndsAt.difference(DateTime.now());
    if (newRemaining <= Duration.zero) {
      cancel();
      return;
    }
    if (newRemaining > _fadeDuration && state.isFadingOut) {
      unawaited(ref.read(videoPlayerProvider).setTemporaryFadeMultiplier(1.0));
    }
    state = SleepTimerState(
      mode: SleepTimerMode.duration,
      remaining: newRemaining,
      endsAt: newEndsAt,
      isFadingOut: newRemaining <= _fadeDuration,
    );
  }

  void setEndOfItem() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(ref.read(videoPlayerProvider).setTemporaryFadeMultiplier(1.0));
    state = const SleepTimerState(mode: SleepTimerMode.endOfItem);
  }

  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    if (state.isFadingOut) {
      unawaited(ref.read(videoPlayerProvider).setTemporaryFadeMultiplier(1.0));
    }
    if (state.isActive) {
      state = const SleepTimerState.off();
    }
  }

  void _tick() {
    if (state.mode != SleepTimerMode.duration || state.endsAt == null) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    final remaining = state.endsAt!.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _ticker?.cancel();
      _ticker = null;
      state = const SleepTimerState.off();
      final player = ref.read(videoPlayerProvider);
      unawaited(_pauseAndRestoreVolume(player));
      return;
    }

    final fading = remaining <= _fadeDuration;
    if (fading) {
      final multiplier = (remaining.inMilliseconds / _fadeDuration.inMilliseconds).clamp(0.05, 1.0);
      unawaited(ref.read(videoPlayerProvider).setTemporaryFadeMultiplier(multiplier));
    }
    state = SleepTimerState(
      mode: SleepTimerMode.duration,
      remaining: remaining,
      endsAt: state.endsAt,
      isFadingOut: fading,
    );
  }

  Future<void> _pauseAndRestoreVolume(MediaControlsWrapper player) async {
    await player.pause();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await player.setTemporaryFadeMultiplier(1.0);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }
}
