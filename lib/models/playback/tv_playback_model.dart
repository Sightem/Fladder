import 'dart:async';
import 'dart:developer';
import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/channel_program.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/live_tv_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/playback/playback_queue_state.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/live_tv_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/src/video_player_helper.g.dart';
import 'package:fladder/util/bitrate_helper.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

final tvSessionControllerProvider = Provider<TvSessionController>((ref) {
  final controller = TvSessionController(ref);
  ref.onDispose(controller.dispose);
  return controller;
});

class TvSessionController {
  TvSessionController(this.ref);

  final Ref ref;

  Timer? _refreshTimer;
  Timer? _tickTimer;
  DateTime? _lastScheduledAt;
  String? _lastGuideProgId;
  bool _isSwitching = false;
  int _consecutiveErrors = 0;
  DateTime? _nextRetryAfter;
  int _generation = 0;

  bool get isTracking => _tickTimer != null;

  void startTracking() {
    _stopTimers();
    _generation++;
    _consecutiveErrors = 0;
    _nextRetryAfter = null;
    unawaited(_switchProgram());

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void stopTracking() {
    _generation++;
    _stopTimers();
    _isSwitching = false;
    _lastGuideProgId = null;
    _consecutiveErrors = 0;
    _nextRetryAfter = null;
  }

  void dispose() {
    stopTracking();
  }

  void _stopTimers() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _lastScheduledAt = null;
  }

  void _tick() {
    final model = ref.read(playBackModel);
    if (model is! TvPlaybackModel) {
      stopTracking();
      return;
    }

    final currentProgram = model.playingProgram;
    if (currentProgram == null || !ref.read(mediaPlaybackProvider).playing) {
      return;
    }

    final now = DateTime.now();

    if (!_isProgramValid(currentProgram, now)) {
      if (_nextRetryAfter == null || !now.isBefore(_nextRetryAfter!)) {
        unawaited(_switchProgram());
      }
      return;
    }

    final start = currentProgram.startDate;
    final end = currentProgram.endDate;
    final newPosition = now.isBefore(start) ? Duration.zero : now.difference(start);
    final newDuration = end.difference(start);

    ref.read(playBackModel.notifier).update((state) => model.copyWith(
          position: newPosition,
          duration: newDuration,
        ));
  }

  bool _isProgramValid(ChannelProgram program, DateTime now) {
    return now.isAfter(program.startDate) && now.isBefore(program.endDate);
  }

  Future<void> _switchProgram() async {
    if (_isSwitching) return;
    final generation = _generation;
    _isSwitching = true;
    try {
      final currentModel = ref.read(playBackModel);
      if (currentModel is! TvPlaybackModel) {
        stopTracking();
        return;
      }

      final tempState = await ref.read(liveTvProvider.notifier).fetchDashboard();
      if (generation != _generation) return;

      final updatedChannel =
          tempState.channels.firstWhereOrNull((c) => c.id == currentModel.channel.id) ?? currentModel.channel;
      final currentChannelPrograms = await ref.read(liveTvProvider.notifier).fetchPrograms(updatedChannel);
      if (generation != _generation) return;

      final channelWithPrograms = updatedChannel.copyChannelWith(programs: currentChannelPrograms);

      final now = DateTime.now();
      final prog = channelWithPrograms.currentProgram;

      final start = prog?.startDate ?? now;
      final end = prog?.endDate ?? now;
      final newPosition = now.isBefore(start) ? Duration.zero : now.difference(start);
      final newDuration = end.difference(start);

      final latestModel = ref.read(playBackModel);
      if (latestModel is! TvPlaybackModel) {
        stopTracking();
        return;
      }

      final newModel = latestModel.copyWith(
        channel: channelWithPrograms,
        currentProgram: prog,
        position: newPosition,
        duration: newDuration,
      );

      ref.read(playBackModel.notifier).update((state) => newModel);

      _consecutiveErrors = 0;
      _nextRetryAfter = null;

      if (prog != null && prog.endDate.isAfter(now)) {
        _scheduleRefreshAt(prog.endDate, generation);
      }

      await _sendNativeGuideUpdate(prog, channelWithPrograms, tempState, latestModel.isNativePlayerBackend);
    } catch (e, stackTrace) {
      _consecutiveErrors++;
      final backoffSeconds = math.min(60, 2 << math.min(_consecutiveErrors, 5));
      _nextRetryAfter = DateTime.now().add(Duration(seconds: backoffSeconds));
      log('TV program switch failed (retry in ${backoffSeconds}s): $e\n$stackTrace');
    } finally {
      _isSwitching = false;
    }
  }

  Future<void> _sendNativeGuideUpdate(
    ChannelProgram? prog,
    ChannelModel channelWithPrograms,
    LiveTvModel tempState,
    bool isNativePlayerBackend,
  ) async {
    if (!isNativePlayerBackend || tempState.channels.isEmpty) {
      return;
    }

    if (prog?.id != null && _lastGuideProgId == prog?.id) {
      return;
    }

    final context = ref.read(localizationContextProvider);

    final guideProgram = prog != null
        ? GuideProgram(
            id: prog.id,
            channelId: channelWithPrograms.id,
            name: prog.name,
            startMs: prog.startDate.millisecondsSinceEpoch,
            endMs: prog.endDate.millisecondsSinceEpoch,
            overview: prog.overview,
            primaryPoster: prog.images?.primary?.path,
            subTitle: context != null ? prog.subLabel(context.localized) : null,
          )
        : null;

    final newGuide = TVGuideModel(
      currentProgram: guideProgram,
      channels: tempState.channels.map(
        (e) {
          final isCurrentChannel = e.id == channelWithPrograms.id;
          return GuideChannel(
            channelId: e.id,
            name: e.name,
            logoUrl: e.images?.primary?.path,
            programs: isCurrentChannel
                ? channelWithPrograms.programs
                    .map((p) => GuideProgram(
                          id: p.id,
                          channelId: e.id,
                          name: p.name,
                          startMs: p.startDate.millisecondsSinceEpoch,
                          endMs: p.endDate.millisecondsSinceEpoch,
                          primaryPoster: p.images?.primary?.path,
                          overview: p.overview,
                          subTitle: context != null ? p.subLabel(context.localized) : null,
                        ))
                    .toList()
                : [],
            programsLoaded: isCurrentChannel,
          );
        },
      ).toList(),
      startMs: tempState.startDate.millisecondsSinceEpoch,
      endMs: tempState.endDate.millisecondsSinceEpoch,
    );

    try {
      log("Sending TV Guide: ${newGuide.channels.length} channels, current program: ${newGuide.currentProgram?.name}");
      await VideoPlayerApi().sendTVGuideModel(newGuide);
      _lastGuideProgId = prog?.id;
    } catch (e, stackTrace) {
      log(e.toString(), stackTrace: stackTrace);
    }
  }

  void _scheduleRefreshAt(DateTime at, int generation) {
    if (_lastScheduledAt != null && _lastScheduledAt!.isAtSameMomentAs(at)) {
      return;
    }

    _refreshTimer?.cancel();
    _lastScheduledAt = at;

    final now = DateTime.now();
    final delay = at.isBefore(now) ? const Duration(seconds: 1) : at.difference(now) + const Duration(seconds: 1);

    _refreshTimer = Timer(delay, () {
      if (generation != _generation) return;
      _lastScheduledAt = null;
      unawaited(_switchProgram());
    });
  }
}

class TvPlaybackModel extends PlaybackModel {
  final ChannelModel channel;

  final bool isNativePlayerBackend;

  final ChannelProgram? currentProgram;

  ChannelProgram? get playingProgram => currentProgram ?? channel.iCurrentProgram;

  @override
  ItemBaseModel get item => playingProgram?.toItemBaseModel() ?? channel;

  @override
  String get resolvedMediaSourceId =>
      mediaStreams?.currentVersionStream?.id ?? playbackInfo?.mediaSources?.firstOrNull?.id ?? channel.id;

  final Duration? position;
  final Duration? duration;

  TvPlaybackModel({
    required this.channel,
    super.playbackInfo,
    required super.item,
    this.position,
    this.duration,
    this.currentProgram,
    this.isNativePlayerBackend = false,
    super.media,
    super.queue,
    super.playbackQueue,
    super.queueSource,
  });

  void startTracking(Ref ref) {
    ref.read(tvSessionControllerProvider).startTracking();
  }

  void stopTracking(Ref ref) {
    ref.read(tvSessionControllerProvider).stopTracking();
  }

  @override
  Future<PlaybackModel?> updatePlaybackPosition(Duration position, bool isPlaying, Ref ref) async {
    return this;
  }

  @override
  Future<PlaybackModel?> playbackStarted(Duration position, Ref ref) async {
    final controller = ref.read(tvSessionControllerProvider);
    if (!controller.isTracking) {
      controller.startTracking();
    }
    await ref.read(jellyApiProvider).sessionsPlayingPost(
          body: PlaybackStartInfo(
            canSeek: true,
            itemId: channel.id,
            mediaSourceId: resolvedMediaSourceId,
            playSessionId: playbackInfo?.playSessionId,
            subtitleStreamIndex: item.streamModel?.defaultSubStreamIndex,
            audioStreamIndex: item.streamModel?.defaultAudioStreamIndex,
            volumeLevel: 100,
            playMethod: PlayMethod.directplay,
            isMuted: false,
            isPaused: false,
            repeatMode: RepeatMode.repeatall,
          ),
        );
    return this;
  }

  @override
  Future<PlaybackModel?> playbackStopped(Duration position, Duration? totalDuration, Ref ref) async {
    ref.read(tvSessionControllerProvider).stopTracking();

    await ref.read(jellyApiProvider).sessionsPlayingStoppedPost(
          body: PlaybackStopInfo(
            itemId: channel.id,
            mediaSourceId: resolvedMediaSourceId,
            playSessionId: playbackInfo?.playSessionId,
          ),
        );
    return this;
  }

  @override
  List<SubStreamModel>? get subStreams => null;

  @override
  List<AudioStreamModel>? get audioStreams => null;

  @override
  PlaybackModel? updateUserData(UserData userData) {
    return copyWith(
      item: item.copyWith(
        userData: userData,
      ),
    );
  }

  @override
  Future<PlaybackModel>? setAudio(AudioStreamModel? model, MediaControlsWrapper player) async => this;

  @override
  Future<PlaybackModel>? setQualityOption(Map<Bitrate, bool> map) async => this;

  @override
  Future<PlaybackModel>? setSubtitle(SubStreamModel? model, MediaControlsWrapper player) async => this;

  @override
  PlaybackModel updatePlaybackQueue(PlaybackQueueState newQueue) => copyWith(playbackQueue: newQueue);

  @override
  PlaybackModel copyWith({
    ChannelModel? channel,
    ChannelProgram? currentProgram,
    bool? isNativePlayerBackend,
    PlaybackInfoResponse? playbackInfo,
    ItemBaseModel? item,
    Duration? position,
    Duration? duration,
    Media? media,
    List<ItemBaseModel>? queue,
    PlaybackQueueState? playbackQueue,
    PlaybackQueueSource? queueSource,
  }) =>
      TvPlaybackModel(
        channel: channel ?? this.channel,
        currentProgram: currentProgram ?? this.currentProgram,
        isNativePlayerBackend: isNativePlayerBackend ?? this.isNativePlayerBackend,
        playbackInfo: playbackInfo ?? this.playbackInfo,
        item: item ?? this.item,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        media: media ?? this.media,
        queue: queue ?? this.queue,
        playbackQueue: playbackQueue ?? this.playbackQueue,
        queueSource: queueSource ?? this.queueSource,
      );
}
