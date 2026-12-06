import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

enum AudioEnhancementMode {
  off,
  nightMode,
  dialogueBoost;

  String get label => switch (this) {
        AudioEnhancementMode.off => 'Off',
        AudioEnhancementMode.nightMode => 'Night Mode',
        AudioEnhancementMode.dialogueBoost => 'Dialogue Boost',
      };

  String get description => switch (this) {
        AudioEnhancementMode.off => 'Original unmodified audio track.',
        AudioEnhancementMode.nightMode => 'Reduces loud peaks and lifts quiet scenes for late-night listening.',
        AudioEnhancementMode.dialogueBoost => 'Enhances vocal frequencies and gently compresses dynamic range.',
      };
}

class AudioEnhancementState {
  final AudioEnhancementMode mode;
  final int boostDb;

  const AudioEnhancementState({
    this.mode = AudioEnhancementMode.off,
    this.boostDb = 0,
  });

  bool get isActive => mode != AudioEnhancementMode.off || boostDb > 0;

  AudioEnhancementState copyWith({
    AudioEnhancementMode? mode,
    int? boostDb,
  }) {
    return AudioEnhancementState(
      mode: mode ?? this.mode,
      boostDb: (boostDb ?? this.boostDb).clamp(0, 12),
    );
  }

  String get summaryLabel {
    final parts = <String>[
      if (mode != AudioEnhancementMode.off) mode.label,
      if (boostDb > 0) '+$boostDb dB',
    ];
    return parts.isEmpty ? 'Off' : parts.join(' • ');
  }

  String get mpvFilterChain {
    final filters = <String>[
      switch (mode) {
        AudioEnhancementMode.off => '',
        AudioEnhancementMode.nightMode => 'acompressor=threshold=-24dB:ratio=4:attack=20:release=250:makeup=4dB',
        AudioEnhancementMode.dialogueBoost =>
          'equalizer=f=1800:t=q:w=1.2:g=4,equalizer=f=3200:t=q:w=1.5:g=3,acompressor=threshold=-20dB:ratio=2.5:attack=20:release=200:makeup=2dB',
      },
      if (boostDb > 0) 'volume=+${boostDb}dB',
    ].where((entry) => entry.isNotEmpty).toList();

    if (filters.isEmpty) return '';
    filters.add('alimiter=limit=0.95');
    return filters.join(',');
  }

  String get mpvFallbackFilterChain => boostDb > 0 ? 'volume=+${boostDb}dB' : '';

  @override
  bool operator ==(Object other) {
    return other is AudioEnhancementState && other.mode == mode && other.boostDb == boostDb;
  }

  @override
  int get hashCode => Object.hash(mode, boostDb);
}

final audioEnhancementProvider = StateNotifierProvider<AudioEnhancementNotifier, AudioEnhancementState>((ref) {
  return AudioEnhancementNotifier(ref);
});

class AudioEnhancementNotifier extends StateNotifier<AudioEnhancementState> {
  static const _modeKey = 'audioEnhancementMode';
  static const _boostKey = 'audioEnhancementBoostDb';

  AudioEnhancementNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static AudioEnhancementState _loadInitial(Ref ref) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final modeName = prefs.getString(_modeKey);
      final mode = AudioEnhancementMode.values.firstWhere(
        (value) => value.name == modeName,
        orElse: () => AudioEnhancementMode.off,
      );
      final boostDb = (prefs.getInt(_boostKey) ?? 0).clamp(0, 12);
      return AudioEnhancementState(mode: mode, boostDb: boostDb);
    } catch (_) {
      return const AudioEnhancementState();
    }
  }

  void setMode(AudioEnhancementMode mode) {
    if (state.mode == mode) return;
    state = state.copyWith(mode: mode);
    _persistAndApply();
  }

  void setBoostDb(int boostDb) {
    final clamped = boostDb.clamp(0, 12);
    if (state.boostDb == clamped) return;
    state = state.copyWith(boostDb: clamped);
    _persistAndApply();
  }

  void reset() {
    if (!state.isActive) return;
    state = const AudioEnhancementState();
    _persistAndApply();
  }

  void _persistAndApply() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      prefs.setString(_modeKey, state.mode.name);
      prefs.setInt(_boostKey, state.boostDb);
    } catch (_) {}
    ref.read(videoPlayerProvider).setAudioEnhancement(state);
  }
}
