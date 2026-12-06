import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fvp/fvp.dart' as fvp;
import 'package:fvp/mdk.dart';
import 'package:image/image.dart' as img;
import 'package:video_player/video_player.dart';

import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/settings/subtitle_settings_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/screens/video_player/video_player.dart' as video_screen;
import 'package:fladder/wrappers/players/base_player.dart';
import 'package:fladder/wrappers/players/player_states.dart';

class LibMDK extends BasePlayer {
  VideoPlayerController? _controller;
  late final player = Player();

  bool externalSubEnabled = false;
  bool _lowResourceMode = false;
  int _loadGeneration = 0;
  AudioSession? _audioSession;

  final StreamController<PlayerState> _stateController = StreamController.broadcast();

  @override
  Stream<PlayerState> get stateStream => _stateController.stream;

  Future<void> _setupAudioSession() async {
    if (kIsWeb || !Platform.isIOS) return;
    _audioSession = await AudioSession.instance;
    await _audioSession?.configure(const AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionMode: AVAudioSessionMode.moviePlayback,
    ));
  }

  @override
  Future<void> init(VideoPlayerSettingsModel settings, {bool lowResourceMode = false}) async {
    await dispose();
    _lowResourceMode = lowResourceMode;
    await _setupAudioSession();

    final advancedOptions = {
      'ffmpeg.enable.all': '1',
      'video.decoders': [
        'D3D11VA',
        'Metal',
        'NVDEC',
        'VAAPI',
        'VideoToolbox',
        'AMediaCodec',
        'FFmpeg',
      ],
      'videoout.hdr': 'yes',
      'videoout.hdr10_metadata': 'yes',
      'videoout.tone_mapping': 'hable', // (or 'mobius', 'reinhard')
      'videoout.tone_mapping.mode': 'auto',
      'videoout.color_space': 'auto',
      'videoout.color_transfer': 'auto',
    };

    fvp.registerWith(
      options: {
        'global': {'log': 'off'},
        'subtitleFontFile': libassFallbackFont,
        if (settings.enableAdvancedVideoOptions) ...advancedOptions,
      },
    );
  }

  VoidCallback? _controllerListener;

  void _disposeControllerSafely(VideoPlayerController? controller) {
    if (controller == null) return;
    final listener = _controllerListener;
    _controllerListener = null;
    if (listener != null) {
      try {
        controller.removeListener(listener);
      } catch (_) {}
    }
    unawaited(controller.pause().catchError((_) {}));
    var disposed = false;
    void disposeOnce() {
      if (disposed) return;
      disposed = true;
      try {
        controller.dispose();
      } catch (_) {}
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => disposeOnce());
    WidgetsBinding.instance.scheduleFrame();
    Timer(const Duration(milliseconds: 250), disposeOnce);
  }

  @override
  Future<void> dispose() async {
    _loadGeneration++;
    unawaited(_audioSession?.setActive(false));
    final oldController = _controller;
    _controller = null;
    _disposeControllerSafely(oldController);
  }

  @override
  Future<void> loadVideo(String url, bool play, {Duration startPosition = Duration.zero}) async {
    final generation = ++_loadGeneration;
    final oldController = _controller;
    _controller = null;
    _disposeControllerSafely(oldController);

    final validUrl = isValidUrl(url);
    final controller = validUrl != null
        ? VideoPlayerController.networkUrl(validUrl)
        : VideoPlayerController.file(File(url));

    await controller.initialize();
    if (generation != _loadGeneration) {
      _disposeControllerSafely(controller);
      return;
    }

    _controller = controller;
    _controllerListener = () => updateState();
    controller.addListener(_controllerListener!);

    if (startPosition != Duration.zero) {
      await controller.seekTo(startPosition);
      if (generation != _loadGeneration) return;
    }

    if (play) {
      unawaited(_audioSession?.setActive(true));
      await controller.play();
      if (generation != _loadGeneration) return;
    }
    controller.setBufferRange(
      min: Duration(seconds: _lowResourceMode ? 5 : 15).inMilliseconds,
      max: Duration(seconds: _lowResourceMode ? 15 : 30).inMilliseconds,
    );
    return setState(lastState.update(
      buffering: true,
    ));
  }

  void setState(PlayerState state) {
    lastState = state;
    _stateController.add(state);
  }

  void updateState() {
    setState(lastState.update(
      playing: _controller?.value.isPlaying ?? false,
      completed: _controller?.value.isCompleted ?? false,
      position: _controller?.value.position ?? Duration.zero,
      duration: _controller?.value.duration ?? Duration.zero,
      volume: (_controller?.value.volume ?? 1.0) * 100,
      rate: _controller?.value.playbackSpeed ?? 1.0,
      buffering: _controller?.value.isBuffering ?? true,
      buffer: calculateBufferedDuration(_controller?.value),
    ));
  }

  Duration calculateBufferedDuration(VideoPlayerValue? value) {
    if (value == null) return Duration.zero;
    if (value.buffered.isEmpty) {
      return Duration.zero;
    }

    return value.buffered.fold(value.position, (total, range) {
      return (total + (range.end - range.start));
    });
  }

  @override
  Future<void> open(BuildContext context) async => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute(
          builder: (context) => const video_screen.VideoPlayer(),
        ),
      );

  @override
  Future<void> pause() async {
    await _controller?.pause();
    updateState();
  }

  @override
  Future<void> play() async {
    unawaited(_audioSession?.setActive(true));
    await _controller?.play();
    updateState();
  }

  @override
  Future<void> playOrPause() async {
    final isPlaying = _controller?.value.isPlaying ?? lastState.playing;
    if (isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async => _controller?.seekTo(position);

  @override
  Future<int> setAudioTrack(AudioStreamModel? model, PlaybackModel playbackModel) async {
    final wantedAudioStream = model ?? playbackModel.defaultAudioStream;
    if (wantedAudioStream == AudioStreamModel.no() || wantedAudioStream == null) {
      _controller?.setAudioTracks([-1]);
      return -1;
    } else {
      final indexOf = playbackModel.audioStreams?.indexOf(wantedAudioStream);
      if (indexOf != null && indexOf >= 1) {
        _controller?.setAudioTracks([indexOf - 1]);
      }
      return wantedAudioStream.index;
    }
  }

  @override
  Future<void> setSpeed(double speed) async => _controller?.setPlaybackSpeed(speed);

  @override
  Future<int> setSubtitleTrack(SubStreamModel? model, PlaybackModel playbackModel) async {
    final wantedSubtitle = model ?? playbackModel.defaultSubStream;
    if (wantedSubtitle == null || wantedSubtitle == SubStreamModel.no()) {
      externalSubEnabled = false;
      _controller?.setSubtitleTracks([-1]);
      return -1;
    }
    if (wantedSubtitle.isExternal && wantedSubtitle.url != null) {
      externalSubEnabled = true;
      _controller?.setExternalSubtitle(wantedSubtitle.url!);
      return wantedSubtitle.index;
    } else {
      if (externalSubEnabled) {
        externalSubEnabled = false;
        _controller?.setExternalSubtitle("");
      }
      final indexOf = playbackModel.subStreams?.indexOf(wantedSubtitle);
      if (indexOf != null && indexOf >= 1) {
        _controller?.setSubtitleTracks([indexOf - 1]);
      }
      return wantedSubtitle.index;
    }
  }

  @override
  Future<Uint8List?> takeScreenshot() async {
    final snapshotData = await _controller?.snapshot();
    final videoTracks = _controller?.getMediaInfo()?.video;
    final videoCodec = (videoTracks != null && videoTracks.isNotEmpty) ? videoTracks.first.codec : null;

    if (snapshotData != null && videoCodec != null) {
      final imgWidth = videoCodec.width;
      final imgHeight = videoCodec.height;
      final image = img.Image.fromBytes(
          width: imgWidth, height: imgHeight, bytes: snapshotData.buffer, numChannels: 4, order: img.ChannelOrder.rgba);

      return img.encodePng(image);
    } else {
      return null;
    }
  }

  @override
  Future<void> stop() async => dispose();

  @override
  Widget? videoWidget(
    Key key,
    BoxFit fit,
  ) =>
      _controller == null
          ? null
          : Container(
              key: key,
              color: Colors.transparent,
              child: LayoutBuilder(
                builder: (context, constraints) => Stack(
                  fit: StackFit.expand,
                  children: [
                    FittedBox(
                      fit: fit,
                      alignment: Alignment.center,
                      child: ValueListenableBuilder<VideoPlayerValue>(
                        valueListenable: _controller ?? ValueNotifier(const VideoPlayerValue.uninitialized()),
                        builder: (context, value, child) {
                          final aspectRatio = value.isInitialized ? value.aspectRatio : 1.77;
                          final controller = _controller;
                          if (controller == null) return const SizedBox.shrink();
                          return SizedBox(
                            width: constraints.maxWidth,
                            child: AspectRatio(
                              aspectRatio: aspectRatio,
                              child: VideoPlayer(controller),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );

  @override
  Widget? subtitles(bool showOverlay, {GlobalKey? controlsKey}) => null;

  @override
  void applySubtitleSettings(SubtitleSettingsModel settings) {
    final c = _controller;
    if (c == null) return;
    c.setProperty('subtitle.font.size', (settings.fontSize * 0.3).toStringAsFixed(1));
    c.setProperty('subtitle.font.bold', settings.fontWeight.value >= FontWeight.bold.value ? '1' : '0');
    c.setProperty('subtitle.color', _colorToMdkRgba(settings.color));
    c.setProperty('subtitle.color.outline', _colorToMdkRgba(settings.outlineColor));
    c.setProperty('subtitle.border', (settings.outlineSize / 2).toStringAsFixed(1));
    c.setProperty('subtitle.color.background', _colorToMdkRgba(settings.backGroundColor));
    c.setProperty('subtitle.alignment.y', '1');
    c.setProperty('subtitle.margin.y', (settings.verticalOffset * 200).round().toString());

    if (settings.backGroundColor.a > 0) {
      c.setProperty('subtitle.shadow', '-1.0');
      c.setProperty('subtitle.box', '1.0');
    } else {
      c.setProperty('subtitle.shadow', (settings.shadow * 3.0).toStringAsFixed(1));
      c.setProperty('subtitle.box', '-1.0');
    }
  }

  static String _colorToMdkRgba(Color c) {
    final r = (c.r * 255).round();
    final g = (c.g * 255).round();
    final b = (c.b * 255).round();
    final a = (c.a * 255).round();
    final rgba = (r << 24) | (g << 16) | (b << 8) | a;
    return '0x${rgba.toRadixString(16).padLeft(8, '0')}';
  }

  @override
  Future<void> setVolume(double volume) async => _controller?.setVolume(volume / 100);

  @override
  Future<void> loop(bool loop) async => _controller?.setLooping(loop);
}
