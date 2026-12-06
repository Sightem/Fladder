import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/playback/playback_queue_state.dart';
import 'package:fladder/models/playback/transcode_playback_model.dart';
import 'package:fladder/models/playback/tv_playback_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/low_resource_provider.dart';
import 'package:fladder/providers/series_track_memory_provider.dart';
import 'package:fladder/providers/settings/client_settings_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/video_bookmarks_provider.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

final mediaPlaybackProvider = StateProvider<MediaPlaybackModel>((ref) => MediaPlaybackModel());

final playBackModel = StateProvider<PlaybackModel?>((ref) => null);

final videoPlayerProvider = StateNotifierProvider<VideoPlayerNotifier, MediaControlsWrapper>((ref) {
  final videoPlayer = VideoPlayerNotifier(ref);
  videoPlayer.init();
  return videoPlayer;
});

class VideoPlayerNotifier extends StateNotifier<MediaControlsWrapper> {
  VideoPlayerNotifier(this.ref) : super(MediaControlsWrapper(ref: ref));

  final Ref ref;

  List<StreamSubscription> subscriptions = [];
  Future<void>? _pendingInit;

  Duration? _pendingStartPosition;
  DateTime? _pendingStartDeadline;
  bool _reportingProgress = false;

  late final mediaState = ref.read(mediaPlaybackProvider.notifier);

  MediaPlaybackModel get playbackState => ref.read(mediaPlaybackProvider);

  void applySettingsChanged(VideoPlayerSettingsModel settings) {
    final currentItem = ref.read(playBackModel)?.item;
    if (currentItem != null) {
      state.applyReplayGain(
        currentItem,
        settings: settings,
      );
    }
  }

  Future<void> ensureInitialized() async {
    if (state.hasPlayer && subscriptions.isNotEmpty) return;
    await init();
  }

  Future<void> init() {
    final inFlight = _pendingInit;
    if (inFlight != null) return inFlight;
    final future = _initInternal();
    _pendingInit = future;
    future.whenComplete(() {
      if (identical(_pendingInit, future)) {
        _pendingInit = null;
      }
    });
    return future;
  }

  Future<void> _initInternal() async {
    await state.stop();
    await state.dispose();
    await state.init();

    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();

    final subscription = state.stateStream.listen((value) {
      updateBuffering(value.buffering);
      updateBuffer(value.buffer);
      updatePlaying(value.playing);
      updatePosition(value.position);
      updateDuration(value.duration);
    });

    subscriptions.add(subscription);
  }

  @override
  void dispose() {
    for (final s in subscriptions) {
      s.cancel();
    }
    subscriptions.clear();
    unawaited(state.dispose());
    super.dispose();
  }

  Future<void> updateBuffering(bool event) async =>
      mediaState.update((state) => state.buffering == event ? state : state.copyWith(buffering: event));

  Future<void> updateBuffer(Duration buffer) async {
    mediaState.update(
      (state) => (state.buffer - buffer).inSeconds.abs() < 1
          ? state
          : state.copyWith(
              buffer: buffer,
            ),
    );
  }

  Future<void> updateDuration(Duration duration) async {
    mediaState.update((state) {
      return (state.duration - duration).inSeconds.abs() < 1
          ? state
          : state.copyWith(
              duration: duration,
            );
    });
  }

  Future<void> updatePlaying(bool event) async {
    final currentState = playbackState;
    if (!state.hasPlayer || currentState.playing == event) return;
    if (currentState.state == VideoPlayerState.disposed) return;
    mediaState.update(
      (state) => state.copyWith(playing: event),
    );
    try {
      await ref.read(playBackModel)?.updatePlaybackPosition(currentState.position, event, ref);
    } catch (_) {
      // Ignore transient network errors when reporting play/pause state.
    }
  }

  Future<void> updatePosition(Duration event) async {
    if (!state.hasPlayer) return;
    if (playbackState.playing == false) return;
    final currentState = playbackState;
    if (currentState.state == VideoPlayerState.disposed) return;

    // Ignore transient 0:00 / pre-seek ticks emitted by mpv/mdk while opening a
    // resumed stream so we don't clobber the server's resume position with 0:00.
    if (_pendingStartPosition != null) {
      final arrived = (event - _pendingStartPosition!).abs() <= const Duration(seconds: 10);
      if (arrived) {
        _pendingStartPosition = null;
        _pendingStartDeadline = null;
      } else if (currentState.buffering ||
          (event < const Duration(seconds: 5) &&
              _pendingStartDeadline != null &&
              DateTime.now().isBefore(_pendingStartDeadline!))) {
        return;
      } else {
        _pendingStartPosition = null;
        _pendingStartDeadline = null;
      }
    }

    final currentPosition = currentState.position;

    if ((currentPosition - event).inSeconds.abs() < 1) return;

    final position = event;

    final lastPosition = currentState.lastPosition;
    final diff = (position.inMilliseconds - lastPosition.inMilliseconds).abs();

    mediaState.update((value) => value.copyWith(position: event));

    if (diff > const Duration(seconds: 10).inMilliseconds && !_reportingProgress) {
      _reportingProgress = true;
      try {
        await ref.read(playBackModel)?.updatePlaybackPosition(position, playbackState.playing, ref);
        mediaState.update((value) => value.copyWith(lastPosition: position));
      } catch (_) {
        // Leave lastPosition unchanged so the next tick retries the report.
      } finally {
        _reportingProgress = false;
      }
    }
  }

  Future<bool> loadPlaybackItem(PlaybackModel model, Duration startPosition) async {
    await state.waitForPendingStop();
    ref.read(tvSessionControllerProvider).stopTracking();
    ref.read(playBackModel)?.dispose();
    await state.stop(keepMediaSession: true);
    ref.read(playbackRateProvider.notifier).state = 1.0;
    ref.read(subtitleTimingOffsetProvider.notifier).state = Duration.zero;
    ref.read(audioDelayOffsetProvider.notifier).state = Duration.zero;
    ref.read(secondarySubtitleProvider.notifier).state = null;
    ref.read(audioOnlyModeProvider.notifier).state = false;
    ref.read(abLoopProvider.notifier).clear();

    final useMinimizedPlayer =
        model.item.type == FladderItemType.audio || model.mediaStreams?.videoStreams.isEmpty == true;
    final effectiveStartPosition = await model.resolvedStartPosition(startPosition);

    if (effectiveStartPosition > const Duration(seconds: 5)) {
      _pendingStartPosition = effectiveStartPosition;
      _pendingStartDeadline = DateTime.now().add(const Duration(seconds: 10));
    } else {
      _pendingStartPosition = null;
      _pendingStartDeadline = null;
    }

    mediaState.update((state) => state.copyWith(
          state: useMinimizedPlayer ? VideoPlayerState.minimized : VideoPlayerState.fullScreen,
          fullScreen: !useMinimizedPlayer,
          buffering: true,
          errorPlaying: false,
          skippedSegments: {},
          position: effectiveStartPosition,
          lastPosition: effectiveStartPosition,
        ));

    final media = model.media;
    PlaybackModel? newPlaybackModel = model;

    if (media != null) {
      try {
        ref.read(playBackModel.notifier).update((state) => newPlaybackModel);
        await state.loadVideo(model, effectiveStartPosition, true);
        await state.setVolume(ref.read(videoPlayerSettingsProvider).volume);

        final seriesPref = ref.read(seriesTrackMemoryProvider.notifier).preferenceFor(model.item);
        final canSwitchTracksInline = newPlaybackModel is! TranscodePlaybackModel;
        final preferredAudio = canSwitchTracksInline ? seriesPref?.matchAudio(model.audioStreams ?? const []) : null;
        final preferredSub = canSwitchTracksInline ? seriesPref?.matchSubtitle(model.subStreams ?? const []) : null;

        if (preferredAudio != null) {
          final updated = await newPlaybackModel.setAudio(preferredAudio, state);
          if (updated != null) {
            newPlaybackModel = updated;
            ref.read(playBackModel.notifier).update((_) => newPlaybackModel);
          }
        } else {
          await state.setAudioTrack(null, model);
        }

        if (preferredSub != null) {
          final updated = await newPlaybackModel.setSubtitle(preferredSub, state);
          if (updated != null) {
            newPlaybackModel = updated;
            ref.read(playBackModel.notifier).update((_) => newPlaybackModel);
          }
        } else {
          await state.setSubtitleTrack(null, model);
        }

        ref.read(mediaPlaybackProvider.notifier).update((state) => state.copyWith(
              state: useMinimizedPlayer ? VideoPlayerState.minimized : VideoPlayerState.fullScreen,
              buffering: true,
              errorPlaying: false,
              skippedSegments: {},
            ));

        await state.play();
        return true;
      } catch (_) {
        mediaState.update((state) => state.copyWith(
              state: VideoPlayerState.disposed,
              buffering: false,
              errorPlaying: true,
            ));
        return false;
      }
    }

    await state.stop(keepMediaSession: false);
    mediaState.update((state) => state.copyWith(
          state: VideoPlayerState.disposed,
          buffering: false,
          errorPlaying: true,
        ));
    return false;
  }

  Future<bool> loadAudioPlaybackItem(
    PlaybackModel model,
    List<ItemBaseModel> queue,
    int currentIndex,
    Duration startPosition,
  ) async {
    await state.waitForPendingStop();
    final currentPlayerState = ref.read(mediaPlaybackProvider).state;
    final keepFullScreenLayout = currentPlayerState == VideoPlayerState.fullScreen;
    final playbackSettings = ref.read(mediaPlaybackProvider);

    ref.read(tvSessionControllerProvider).stopTracking();
    ref.read(playBackModel)?.dispose();
    if (ref.read(playBackModel) != null) {
      await state.stop(keepMediaSession: true);
    }

    ref.read(subtitleTimingOffsetProvider.notifier).state = Duration.zero;
    ref.read(audioDelayOffsetProvider.notifier).state = Duration.zero;
    ref.read(secondarySubtitleProvider.notifier).state = null;
    ref.read(audioOnlyModeProvider.notifier).state = false;
    ref.read(abLoopProvider.notifier).clear();

    final initializedQueueState = PlaybackQueueState.fromQueue(
      queue,
      initialItemId: queue[currentIndex.clamp(0, queue.length - 1)].id,
      shuffleEnabled: playbackSettings.shuffleEnabled,
      repeatMode: playbackSettings.repeatMode,
    );
    final queuedModel = model.updatePlaybackQueue(initializedQueueState);
    final effectiveStartPosition = await queuedModel.resolvedStartPosition(startPosition);

    ref.read(playBackModel.notifier).update((state) => queuedModel);
    ref.read(playbackRateProvider.notifier).state = 1.0;

    mediaState.update((state) => state.copyWith(
          state: keepFullScreenLayout ? VideoPlayerState.fullScreen : VideoPlayerState.minimized,
          fullScreen: keepFullScreenLayout,
          buffering: true,
          errorPlaying: false,
          skippedSegments: {},
          duration: queuedModel.item.overview.runTime ?? Duration.zero,
        ));

    await state.loadAudioQueue(queue, currentIndex, effectiveStartPosition, true);
    await state.setVolume(ref.read(videoPlayerSettingsProvider).volume);

    final loadedState = state.lastState;
    mediaState.update((s) => s.copyWith(
          buffering: loadedState?.buffering ?? false,
          playing: loadedState?.playing ?? true,
          position: effectiveStartPosition,
          duration: queuedModel.item.overview.runTime ?? Duration.zero,
        ));
    return true;
  }

  Future<void> reorderAudioQueueSection(
    AudioQueueSection section,
    int oldIndex,
    int newIndex,
  ) async {
    await state.reorderAudioQueueSection(section, oldIndex, newIndex);
  }

  Future<void> addToTemporaryQueue(List<ItemBaseModel> items) async {
    if (items.isEmpty) return;
    if (ref.read(playBackModel) == null) {
      final model = await ref.read(playbackModelHelper).createPlaybackModel(null, items.first, libraryQueue: items);
      if (model != null) await loadAudioPlaybackItem(model, items, 0, Duration.zero);
      return;
    }
    await state.addToTemporaryQueue(items);
  }

  Future<void> clearTemporaryQueue() async {
    state.clearTemporaryQueue();
  }

  Future<void> removeAudioQueueItem(ItemBaseModel item) async {
    await state.removeAudioQueueItem(item.id);
  }

  Future<void> removeAudioQueueSectionItem(
    AudioQueueSection section,
    int sectionIndex,
  ) async {
    await state.removeAudioQueueSectionItem(section, sectionIndex);
  }

  Future<void> playAudioQueueItem(ItemBaseModel item) async {
    if (ref.read(playBackModel) == null) return;
    await state.jumpToQueueItem(item);
  }

  Future<void> openPlayer(BuildContext context) async {
    if (ref.read(lowResourceModeProvider)) PaintingBinding.instance.imageCache.clear();
    return state.openPlayer(context);
  }

  Future<bool> takeScreenshot() async {
    final syncPath = ref.read(clientSettingsProvider).syncPath;
    // Early return here if we don't have a set/valid path. Skips actually taking the screenshot
    // which would be discarded.
    if (syncPath == null) {
      return false;
    }

    final screenshotsPath = p.join(syncPath, "Screenshots");
    final screenshotBuf = await state.takeScreenshot();

    if (screenshotBuf != null) {
      final savePathDirectory = Directory(screenshotsPath);

      if (!await savePathDirectory.exists()) {
        await savePathDirectory.create(recursive: true);
      }

      final fileExtension = "png";
      final paddingAmount = 3;

      int maxNumber = 0;

      await for (var file in savePathDirectory.list()) {
        final finalSegment = file.uri.pathSegments.last;

        if (file is File && p.extension(finalSegment) == ".$fileExtension") {
          final match = RegExp(r'(\d+)').firstMatch(finalSegment);

          if (match != null) {
            final fileNumber = int.parse(match.group(0)!);

            if (fileNumber > maxNumber) {
              maxNumber = fileNumber;
            }
          }
        }
      }

      maxNumber += 1;

      final maxNumberStr = maxNumber.toString().padLeft(paddingAmount, '0');
      final screenshotName = '$maxNumberStr.$fileExtension';
      final screenshotPath = p.join(screenshotsPath, screenshotName);

      final screenshotFile = File(screenshotPath);
      await screenshotFile.writeAsBytes(screenshotBuf);

      return true;
    }

    return false;
  }
}
