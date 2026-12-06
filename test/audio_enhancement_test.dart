import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/providers/audio_enhancement_provider.dart';

void main() {
  group('AudioEnhancementState', () {
    test('defaults to off with empty filter chain', () {
      const state = AudioEnhancementState();
      expect(state.isActive, isFalse);
      expect(state.summaryLabel, 'Off');
      expect(state.mpvFilterChain, isEmpty);
      expect(state.mpvFallbackFilterChain, isEmpty);
    });

    test('night mode includes acompressor and alimiter', () {
      const state = AudioEnhancementState(mode: AudioEnhancementMode.nightMode);
      expect(state.isActive, isTrue);
      expect(state.summaryLabel, 'Night Mode');
      expect(state.mpvFilterChain, contains('acompressor='));
      expect(state.mpvFilterChain, endsWith(',alimiter=limit=0.95'));
      expect(state.mpvFallbackFilterChain, isEmpty);
    });

    test('dialogue boost with volume boost chains eq, acompressor, volume, and limiter', () {
      const state = AudioEnhancementState(
        mode: AudioEnhancementMode.dialogueBoost,
        boostDb: 6,
      );
      expect(state.isActive, isTrue);
      expect(state.summaryLabel, 'Dialogue Boost • +6 dB');
      expect(state.mpvFilterChain, contains('equalizer=f=1800'));
      expect(state.mpvFilterChain, contains('volume=+6dB'));
      expect(state.mpvFilterChain, endsWith(',alimiter=limit=0.95'));
      expect(state.mpvFallbackFilterChain, 'volume=+6dB');
    });

    test('copyWith clamps boostDb between 0 and 12', () {
      const state = AudioEnhancementState();
      expect(state.copyWith(boostDb: 20).boostDb, 12);
      expect(state.copyWith(boostDb: -5).boostDb, 0);
    });
  });
}
