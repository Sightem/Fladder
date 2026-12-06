import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/providers/session_info_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/wrappers/players/player_states.dart';

class VideoPlayerStatsHud extends ConsumerWidget {
  const VideoPlayerStatsHud({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(statsOverlayVisibleProvider);
    if (!visible) return const SizedBox.shrink();
    return const _StatsHudBody();
  }
}

class _StatsHudBody extends ConsumerStatefulWidget {
  const _StatsHudBody();

  @override
  ConsumerState<_StatsHudBody> createState() => _StatsHudBodyState();
}

class _StatsHudBodyState extends ConsumerState<_StatsHudBody> {
  Timer? _pollTimer;
  PlaybackTelemetry? _telemetry;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling || !mounted) return;
    _polling = true;
    try {
      final data = await ref.read(videoPlayerProvider).getPlaybackTelemetry();
      if (mounted) {
        setState(() => _telemetry = data);
      }
    } finally {
      _polling = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(playBackModel);
    final playback = ref.watch(mediaPlaybackProvider);
    final sessionInfo = ref.watch(sessionInfoProvider);
    final backend = ref.watch(videoPlayerProvider.select((value) => value.backend));
    final t = _telemetry;

    final videoStream = model?.mediaStreams?.videoStreams.isNotEmpty == true ? model!.mediaStreams!.videoStreams.first : null;
    final audioStream = model?.mediaStreams?.currentAudioStream;

    final methodParts = <String>[
      model.label(context) ?? 'Playing',
      if (backend != null) backend.label(context),
      if (t?.hwdec != null && t!.hwdec != 'no') 'HW: ${t.hwdec}' else if (t?.hwdec == 'no') 'SW',
    ];

    final videoCodec = t?.videoCodec ?? videoStream?.codec;
    final resolution = t?.resolutionLabel ??
        (videoStream != null && videoStream.width > 0 && videoStream.height > 0
            ? '${videoStream.width}x${videoStream.height}'
            : null);
    final videoParts = <String>[
      if (videoCodec != null && videoCodec.isNotEmpty) videoCodec.toUpperCase(),
      if (resolution != null) resolution,
      if (t?.hdrLabel != null) t!.hdrLabel!,
      if (t?.fps != null && t!.fps! > 0) '${t.fps!.toStringAsFixed(2)} fps',
    ];

    final videoMetaParts = <String>[
      if (PlaybackTelemetry.formatBitrate(t?.videoBitrate) != null) PlaybackTelemetry.formatBitrate(t?.videoBitrate)!,
      if (t?.pixelFormat != null) t!.pixelFormat!,
      if (t?.droppedFrames != null) 'Dropped: ${t!.droppedFrames}',
    ];

    final audioCodec = t?.audioCodec ?? audioStream?.codec;
    final audioParts = <String>[
      if (audioCodec != null && audioCodec.isNotEmpty) audioCodec.toUpperCase(),
      if (t?.audioChannels != null && t!.audioChannels! > 0) '${t.audioChannels}ch',
      if (t?.audioSampleRate != null && t!.audioSampleRate! > 0)
        '${(t.audioSampleRate! / 1000).toStringAsFixed(1)} kHz',
      if (PlaybackTelemetry.formatBitrate(t?.audioBitrate) != null) PlaybackTelemetry.formatBitrate(t?.audioBitrate)!,
    ];

    final bufferAheadSec = t?.cacheSeconds ??
        ((playback.buffer - playback.position).inMilliseconds / 1000.0).clamp(0.0, 9999.0);
    final syncParts = <String>[
      'Cache: ${bufferAheadSec.toStringAsFixed(1)}s',
      if (t?.avSyncSeconds != null) 'A/V: ${(t!.avSyncSeconds! * 1000).toStringAsFixed(1)} ms',
      if (sessionInfo.transCodeInfo?.completionPercentage != null)
        'Transcode: ${sessionInfo.transCodeInfo!.completionPercentage!.toStringAsFixed(0)}%',
    ];

    const labelStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11,
      color: Colors.white70,
      fontWeight: FontWeight.w600,
    );
    const valueStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: 11,
      color: Colors.white,
    );

    Widget statRow(String label, String value) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 54, child: Text(label, style: labelStyle)),
          Flexible(child: Text(value, style: valueStyle)),
        ],
      );
    }

    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 56, left: 16, right: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3,
                  children: [
                    statRow('Stream', methodParts.join(' • ')),
                    if (videoParts.isNotEmpty) statRow('Video', videoParts.join(' • ')),
                    if (videoMetaParts.isNotEmpty) statRow('Detail', videoMetaParts.join(' • ')),
                    if (audioParts.isNotEmpty) statRow('Audio', audioParts.join(' • ')),
                    statRow('Buffer', syncParts.join(' • ')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
