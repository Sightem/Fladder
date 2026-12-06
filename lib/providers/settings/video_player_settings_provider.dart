import 'dart:async';
import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:fladder/util/screen_brightness_helper.dart';
import 'package:volume_controller/volume_controller.dart';

import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/settings/key_combinations.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

final videoPlayerSettingsProvider =
    StateNotifierProvider<VideoPlayerSettingsProviderNotifier, VideoPlayerSettingsModel>((ref) {
  return VideoPlayerSettingsProviderNotifier(ref);
});

final subtitleTimingOffsetProvider = StateProvider<Duration>((ref) => Duration.zero);

final audioDelayOffsetProvider = StateProvider<Duration>((ref) => Duration.zero);

final playbackRateProvider = StateProvider<double>((ref) => 1.0);

final videoPlayerLockedProvider = StateProvider<bool>((ref) => false);

final statsOverlayVisibleProvider = StateProvider<bool>((ref) => false);

final playerOrientationOverrideProvider = StateProvider<Orientation?>((ref) => null);

final secondarySubtitleProvider = StateProvider<SubStreamModel?>((ref) => null);

final audioOnlyModeProvider = StateProvider<bool>((ref) => false);

class VideoPlayerSettingsProviderNotifier extends StateNotifier<VideoPlayerSettingsModel> {
  VideoPlayerSettingsProviderNotifier(this.ref) : super(_sanitizeCrossfade(VideoPlayerSettingsModel()));

  final Ref ref;

  @override
  set state(VideoPlayerSettingsModel value) {
    value = _sanitizeCrossfade(value);
    final oldState = super.state;
    super.state = value;
    ref.read(sharedUtilityProvider).videoPlayerSettings = value;
    if (!oldState.playerSame(value)) {
      ref.read(videoPlayerProvider.notifier).init();
    }
    if (oldState.enableReplayGain != value.enableReplayGain ||
        oldState.replayGainVolumeLevel != value.replayGainVolumeLevel) {
      ref.read(videoPlayerProvider.notifier).applySettingsChanged(value);
    }
  }

  void setScreenBrightness(double? value) async {
    if (!canControlScreenBrightness) return;
    state = state.copyWith(
      screenBrightness: value,
    );
    if (state.screenBrightness != null) {
      await setAppScreenBrightness(state.screenBrightness!);
    } else {
      await resetAppScreenBrightness();
    }
  }

  void setSavedBrightness() {
    if (state.screenBrightness != null) {
      setAppScreenBrightness(state.screenBrightness!);
    }
  }

  void setFillScreen(bool? value, {BuildContext? context}) {
    state = state.copyWith(fillScreen: value ?? false);
  }

  void setHardwareAccel(bool? value) => state = state.copyWith(hardwareAccel: value ?? true);
  void setUseLibass(bool? value) => state = state.copyWith(useLibass: value ?? false);
  void setMediaTunneling(bool? value) => state = state.copyWith(enableTunneling: value ?? false);
  void setBufferSize(int? value) => state = state.copyWith(bufferSize: (value != null && value > 0) ? value : 32);
  void setFitType(BoxFit? value) => state = state.copyWith(videoFit: value ?? BoxFit.contain);
  void setScreensaver(Screensaver? value) => state = state.copyWith(screensaver: value ?? Screensaver.black);

  void setVolume(double value) {
    _setVolume(value);
  }

  void steppedVolume(int i) {
    final value = (state.volume + i).clamp(0, 100).toDouble();
    _setVolume(value);
  }

  void _setVolume(double value) {
    final clamped = value.clamp(0.0, 100.0).toDouble();
    state = state.copyWith(internalVolume: clamped);
    if (!kIsWeb && {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform)) {
      ref.read(videoPlayerProvider).setVolume(100);
      VolumeController.instance.showSystemUI = false;
      unawaited(VolumeController.instance.setVolume(clamped / 100).catchError((_) {}));
      log("Setting system volume to $clamped");
    } else {
      ref.read(videoPlayerProvider).setVolume(clamped);
    }
  }

  void steppedSpeed(double i) {
    var value = double.parse(
      ((ref.read(playbackRateProvider) + i).clamp(0.25, 3)).toStringAsFixed(2),
    );

    if ((value - 1.0).abs() <= 0.06) {
      value = 1.0;
    }

    ref.read(playbackRateProvider.notifier).state = value;
    ref.read(videoPlayerProvider).setSpeed(value);
  }

  void toggleOrientation(Set<DeviceOrientation>? orientation) =>
      state = state.copyWith(allowedOrientations: orientation);

  void setShortcuts(MapEntry<VideoHotKeys, KeyCombination> newEntry) {
    state = state.copyWith(hotKeys: state.hotKeys.setOrRemove(newEntry, state.defaultShortCuts));
  }

  void nextChapter() {
    final chapters = ref.read(playBackModel)?.chapters ?? [];
    final currentPosition = ref.read(videoPlayerProvider.select((value) => value.lastState?.position));

    if (chapters.isNotEmpty && currentPosition != null) {
      final target = chapters.nextChapter(currentPosition);
      if (target != null) {
        ref.read(videoPlayerProvider).seek(target.startPosition);
      }
    }
  }

  void prevChapter() {
    final chapters = ref.read(playBackModel)?.chapters ?? [];
    final currentPosition = ref.read(videoPlayerProvider.select((value) => value.lastState?.position));

    if (chapters.isNotEmpty && currentPosition != null) {
      final target = chapters.previousChapter(currentPosition);
      if (target != null) {
        ref.read(videoPlayerProvider).seek(target.startPosition);
      }
    }
  }

  void setEnableSpeedBoost(bool value) => state = state.copyWith(enableSpeedBoost: value);

  void setSpeedBoostRate(double value) {
    final clampedValue = value.clamp(0.25, 3.0);
    state = state.copyWith(speedBoostRate: clampedValue);
  }

  void setEnableDoubleTapSeek(bool value) => state = state.copyWith(enableDoubleTapSeek: value);

  void setEnableAdvancedVideoOptions(bool value) => state = state.copyWith(enableAdvancedVideoOptions: value);

  void setEnableEdgeGestures(bool value) => state = state.copyWith(enableEdgeGestures: value);

  void setReverseEdgeGestures(bool value) => state = state.copyWith(reverseEdgeGestures: value);

  void setEnablePictureInPicture(bool value) => state = state.copyWith(enablePictureInPicture: value);

  void setEnableReplayGain(bool value) => state = state.copyWith(enableReplayGain: value);

  void setEnablePlayPauseFade(bool value) => state = state.copyWith(enablePlayPauseFade: value);

  void setReplayGainVolumeLevel(ReplayGainVolumeLevel value) => state = state.copyWith(replayGainVolumeLevel: value);

  void setEnableCrossfade(bool value) {
    state = state.copyWith(enableCrossfade: value && state.canUseCrossfade);
  }

  void setCrossfadeDurationMs(int value) => state = state.copyWith(crossfadeDurationMs: value);

  void setRefreshRateSwitching(bool value) => state = state.copyWith(refreshRateSwitching: value);

  static VideoPlayerSettingsModel _sanitizeCrossfade(VideoPlayerSettingsModel value) {
    if (!value.canUseCrossfade && value.enableCrossfade) {
      return value.copyWith(enableCrossfade: false);
    }
    return value;
  }

  void setAmbientBlur(bool value) => state = state.copyWith(ambientBlur: value);
}
