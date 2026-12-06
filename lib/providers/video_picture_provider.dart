import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

class VideoPictureSettings {
  final int brightness;
  final int contrast;
  final int saturation;
  final int gamma;
  final int hue;
  final bool deband;
  final bool deinterlace;

  const VideoPictureSettings({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.gamma = 0,
    this.hue = 0,
    this.deband = false,
    this.deinterlace = false,
  });

  bool get hasColorChanges => brightness != 0 || contrast != 0 || saturation != 0 || gamma != 0 || hue != 0;

  bool get isModified => hasColorChanges || deband || deinterlace;

  String get summaryLabel {
    final parts = <String>[
      if (hasColorChanges) 'Custom',
      if (deband) 'Deband',
      if (deinterlace) 'Deinterlace',
    ];
    return parts.isEmpty ? 'Default' : parts.join(' • ');
  }

  VideoPictureSettings copyWith({
    int? brightness,
    int? contrast,
    int? saturation,
    int? gamma,
    int? hue,
    bool? deband,
    bool? deinterlace,
  }) {
    return VideoPictureSettings(
      brightness: (brightness ?? this.brightness).clamp(-50, 50),
      contrast: (contrast ?? this.contrast).clamp(-50, 50),
      saturation: (saturation ?? this.saturation).clamp(-50, 50),
      gamma: (gamma ?? this.gamma).clamp(-50, 50),
      hue: (hue ?? this.hue).clamp(-50, 50),
      deband: deband ?? this.deband,
      deinterlace: deinterlace ?? this.deinterlace,
    );
  }
}

final videoPictureProvider = StateNotifierProvider<VideoPictureNotifier, VideoPictureSettings>((ref) {
  return VideoPictureNotifier(ref);
});

class VideoPictureNotifier extends StateNotifier<VideoPictureSettings> {
  static const _debandKey = 'videoPictureDeband';
  static const _deinterlaceKey = 'videoPictureDeinterlace';

  VideoPictureNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static VideoPictureSettings _loadInitial(Ref ref) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      return VideoPictureSettings(
        deband: prefs.getBool(_debandKey) ?? false,
        deinterlace: prefs.getBool(_deinterlaceKey) ?? false,
      );
    } catch (_) {
      return const VideoPictureSettings();
    }
  }

  void update(VideoPictureSettings next) {
    state = next;
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      prefs.setBool(_debandKey, next.deband);
      prefs.setBool(_deinterlaceKey, next.deinterlace);
    } catch (_) {}
    ref.read(videoPlayerProvider).setVideoPictureSettings(next);
  }

  void reset() => update(const VideoPictureSettings());
}
