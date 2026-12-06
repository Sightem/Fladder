class PlayerState {
  bool playing;
  bool completed;
  Duration position;
  Duration duration;
  double volume;
  double rate;
  bool buffering;
  Duration buffer;

  PlayerState({
    this.playing = false,
    this.completed = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 100,
    this.rate = 1.0,
    this.buffering = true,
    this.buffer = Duration.zero,
  });

  PlayerState update({
    bool? playing,
    bool? completed,
    bool? buffering,
    Duration? position,
    Duration? duration,
    double? volume,
    double? rate,
    Duration? buffer,
  }) {
    if (playing != null) this.playing = playing;
    if (completed != null) this.completed = completed;
    if (buffering != null) this.buffering = buffering;
    if (position != null) this.position = position;
    if (duration != null) this.duration = duration;
    if (volume != null) this.volume = volume;
    if (rate != null) this.rate = rate;
    if (buffer != null) this.buffer = buffer;
    return this;
  }
}

class PlayerStream {
  final Stream<bool> playing;
  final Stream<bool> completed;
  final Stream<Duration> position;
  final Stream<Duration> duration;
  final Stream<double> volume;
  final Stream<double> rate;
  final Stream<bool> buffering;
  final Stream<Duration> buffer;

  const PlayerStream(
    this.playing,
    this.completed,
    this.position,
    this.duration,
    this.volume,
    this.rate,
    this.buffering,
    this.buffer,
  );

  void bindToState(PlayerState state) {
    playing.listen((value) => state.update(playing: value));
    buffering.listen((value) => state.update(buffering: value));
    position.listen((value) => state.update(position: value));
    duration.listen((value) => state.update(duration: value));
    volume.listen((value) => state.update(volume: value));
    rate.listen((value) => state.update(rate: value));
    buffer.listen((value) => state.update(buffer: value));
  }
}

class PlaybackTelemetry {
  final String? videoCodec;
  final int? videoWidth;
  final int? videoHeight;
  final String? pixelFormat;
  final String? colorGamma;
  final String? colorPrimaries;
  final String? hwdec;
  final double? fps;
  final int? droppedFrames;
  final double? videoBitrate;
  final String? audioCodec;
  final int? audioChannels;
  final int? audioSampleRate;
  final double? audioBitrate;
  final double? avSyncSeconds;
  final double? cacheSeconds;

  const PlaybackTelemetry({
    this.videoCodec,
    this.videoWidth,
    this.videoHeight,
    this.pixelFormat,
    this.colorGamma,
    this.colorPrimaries,
    this.hwdec,
    this.fps,
    this.droppedFrames,
    this.videoBitrate,
    this.audioCodec,
    this.audioChannels,
    this.audioSampleRate,
    this.audioBitrate,
    this.avSyncSeconds,
    this.cacheSeconds,
  });

  String? get resolutionLabel {
    if (videoWidth == null || videoHeight == null || videoWidth! <= 0 || videoHeight! <= 0) {
      return null;
    }
    return '${videoWidth}x$videoHeight';
  }

  String? get hdrLabel {
    final gamma = (colorGamma ?? '').toLowerCase();
    if (gamma.contains('pq') || gamma.contains('2084')) return 'HDR10/PQ';
    if (gamma.contains('hlg')) return 'HLG';
    if (gamma.contains('dolby') || gamma.contains('dovi')) return 'Dolby Vision';
    if (gamma.isNotEmpty) return 'SDR';
    return null;
  }

  static String? formatBitrate(double? bps) {
    if (bps == null || !bps.isFinite || bps <= 0) return null;
    if (bps >= 1000000) {
      return '${(bps / 1000000).toStringAsFixed(2)} Mbps';
    }
    return '${(bps / 1000).toStringAsFixed(0)} kbps';
  }
}
