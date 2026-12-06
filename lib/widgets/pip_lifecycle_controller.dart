import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/wrappers/pip_manager.dart';

class PipLifecycleController extends ConsumerStatefulWidget {
  const PipLifecycleController({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PipLifecycleController> createState() => _PipLifecycleControllerState();
}

class _PipLifecycleControllerState extends ConsumerState<PipLifecycleController> {
  PipManager? _pipManager;

  @override
  void initState() {
    super.initState();
    if (pipPlatformSupported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _registerPipControls();
        _applyCurrent();
      });
    }
  }

  @override
  void dispose() {
    if (!kIsWeb && Platform.isIOS) {
      try {
        ref.read(videoPlayerProvider).setForceInternalSubtitles(false);
      } catch (_) {}
    }
    _pipManager?.setControlCallbacks();
    _pipManager = null;
    super.dispose();
  }

  void _registerPipControls() {
    final manager = ref.read(pipManagerProvider);
    _pipManager = manager;
    manager.setControlCallbacks(
      onSetPlaying: (playing) {
        if (!mounted) return;
        final player = ref.read(videoPlayerProvider);
        if (playing) {
          player.play();
        } else {
          player.pause();
        }
      },
      onSkipByInterval: (delta) {
        if (!mounted) return;
        final playback = ref.read(mediaPlaybackProvider);
        var target = playback.position + delta;
        if (target < Duration.zero) {
          target = Duration.zero;
        }
        if (playback.duration > Duration.zero && target > playback.duration) {
          target = playback.duration;
        }
        ref.read(videoPlayerProvider).seek(target);
      },
      onClosedByUser: () {
        if (!mounted) return;
        ref.read(videoPlayerProvider).pause();
      },
    );
  }

  void _applyCurrent() {
    if (!mounted) return;
    final playback = ref.read(mediaPlaybackProvider);
    final autoEnter = ref.read(videoPlayerSettingsProvider).enablePictureInPicture;
    final isAudioPlayback = ref.read(playBackModel)?.isAudioPlayback ?? false;
    _apply(playback.state, autoEnter, isAudioPlayback: isAudioPlayback);
    _syncPlaybackState(playback, isAudioPlayback: isAudioPlayback);
  }

  void _apply(
    VideoPlayerState state,
    bool autoEnter, {
    required bool isAudioPlayback,
  }) {
    final manager = ref.read(pipManagerProvider);
    final autoEnterAllowed = autoEnter && !isAudioPlayback;
    if ((state == VideoPlayerState.fullScreen || state == VideoPlayerState.minimized) && !isAudioPlayback) {
      manager.enable(aspectWidth: 16.0, aspectHeight: 9.0, autoEnter: autoEnterAllowed);
    } else {
      manager.disable();
    }
  }

  void _syncPlaybackState(
    MediaPlaybackModel playback, {
    required bool isAudioPlayback,
  }) {
    if (isAudioPlayback) return;
    if (playback.state != VideoPlayerState.fullScreen && playback.state != VideoPlayerState.minimized) {
      return;
    }
    final rate = ref.read(playbackRateProvider);
    ref.read(pipManagerProvider).updatePlaybackState(
          playing: playback.playing,
          position: playback.position,
          duration: playback.duration,
          rate: rate,
        );
  }

  @override
  Widget build(BuildContext context) {
    if (!pipPlatformSupported) {
      return widget.child;
    }
    ref.listen<VideoPlayerState>(
      mediaPlaybackProvider.select((v) => v.state),
      (previous, next) {
        if (previous == next) return;
        final autoEnter = ref.read(videoPlayerSettingsProvider).enablePictureInPicture;
        final isAudioPlayback = ref.read(playBackModel)?.isAudioPlayback ?? false;
        _apply(next, autoEnter, isAudioPlayback: isAudioPlayback);
        _syncPlaybackState(ref.read(mediaPlaybackProvider), isAudioPlayback: isAudioPlayback);
      },
    );
    ref.listen<bool>(
      videoPlayerSettingsProvider.select((v) => v.enablePictureInPicture),
      (previous, next) {
        if (previous == next) return;
        final state = ref.read(mediaPlaybackProvider).state;
        final isAudioPlayback = ref.read(playBackModel)?.isAudioPlayback ?? false;
        _apply(state, next, isAudioPlayback: isAudioPlayback);
      },
    );
    ref.listen<bool>(
      playBackModel.select((value) => value?.isAudioPlayback ?? false),
      (previous, next) {
        if (previous == next) return;
        final playback = ref.read(mediaPlaybackProvider);
        final autoEnter = ref.read(videoPlayerSettingsProvider).enablePictureInPicture;
        _apply(playback.state, autoEnter, isAudioPlayback: next);
        _syncPlaybackState(playback, isAudioPlayback: next);
      },
    );
    ref.listen<(bool, Duration, Duration)>(
      mediaPlaybackProvider.select((v) => (v.playing, v.position, v.duration)),
      (previous, next) {
        if (previous == next) return;
        final isAudioPlayback = ref.read(playBackModel)?.isAudioPlayback ?? false;
        _syncPlaybackState(ref.read(mediaPlaybackProvider), isAudioPlayback: isAudioPlayback);
      },
    );
    ref.listen<double>(
      playbackRateProvider,
      (previous, next) {
        if (previous == next) return;
        final isAudioPlayback = ref.read(playBackModel)?.isAudioPlayback ?? false;
        _syncPlaybackState(ref.read(mediaPlaybackProvider), isAudioPlayback: isAudioPlayback);
      },
    );
    if (!kIsWeb && Platform.isIOS) {
      ref.listen<AsyncValue<bool>>(
        pipStateProvider,
        (previous, next) {
          final prevInPip = previous?.asData?.value ?? false;
          final nextInPip = next.asData?.value ?? false;
          if (prevInPip == nextInPip) return;
          ref.read(videoPlayerProvider).setForceInternalSubtitles(nextInPip);
        },
      );
    }

    final inPip = ref.watch(pipStateProvider).asData?.value ?? false;
    final state = ref.watch(mediaPlaybackProvider.select((v) => v.state));
    final useFlutterMinimizedPipSurface = kIsWeb || !Platform.isIOS;
    final showMinimizedPipOverlay = useFlutterMinimizedPipSurface && inPip && state == VideoPlayerState.minimized;
    final player = showMinimizedPipOverlay ? ref.watch(videoPlayerProvider) : null;
    final video = player?.videoWidget(const ValueKey('pip_minimized_video'), BoxFit.contain);
    final subtitle = player?.subtitleWidget(false);
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: showMinimizedPipOverlay,
          child: widget.child,
        ),
        if (showMinimizedPipOverlay)
          ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ?video,
                ?subtitle,
              ],
            ),
          ),
      ],
    );
  }
}
