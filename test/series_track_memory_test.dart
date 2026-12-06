import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/providers/series_track_memory_provider.dart';

AudioStreamModel _audio(int index, String language, String title) {
  return AudioStreamModel(
    name: title,
    displayTitle: title,
    codec: 'aac',
    language: language,
    channelLayout: '5.1',
    sampleRate: 48000,
    channels: 6,
    bitRate: 384000,
    bitDepth: null,
    profile: null,
    spatialFormat: null,
    isDefault: false,
    isExternal: false,
    index: index,
  );
}

SubStreamModel _sub(int index, String language, String title) {
  return SubStreamModel(
    name: title,
    id: '$index',
    title: title,
    displayTitle: title,
    language: language,
    codec: 'subrip',
    isDefault: false,
    isExternal: false,
    index: index,
    supportsExternalStream: true,
  );
}

void main() {
  group('SeriesTrackPreference', () {
    test('matches exact language + title before falling back to language', () {
      const pref = SeriesTrackPreference(
        audioLanguage: 'jpn',
        audioTitle: 'Japanese Stereo',
      );
      final tracks = [
        AudioStreamModel.no(),
        _audio(1, 'eng', 'English 5.1'),
        _audio(2, 'jpn', 'Japanese 5.1'),
        _audio(3, 'jpn', 'Japanese Stereo'),
      ];
      expect(pref.matchAudio(tracks)?.index, 3);
    });

    test('falls back to matching language when episode title differs', () {
      const pref = SeriesTrackPreference(
        audioLanguage: 'jpn',
        audioTitle: 'Japanese Old Title',
      );
      final tracks = [
        AudioStreamModel.no(),
        _audio(1, 'eng', 'English 5.1'),
        _audio(2, 'jpn', 'Japanese 2.0'),
      ];
      expect(pref.matchAudio(tracks)?.index, 2);
    });

    test('returns off subtitle track when subtitlesEnabled is false', () {
      const pref = SeriesTrackPreference(
        subtitlesEnabled: false,
        subtitleLanguage: 'eng',
      );
      final tracks = [
        SubStreamModel.no(),
        _sub(1, 'eng', 'English'),
      ];
      expect(pref.matchSubtitle(tracks)?.index, SubStreamModel.no().index);
    });

    test('respects forced vs full subtitle preference for remembered language', () {
      const fullPref = SeriesTrackPreference(
        subtitlesEnabled: true,
        subtitleLanguage: 'eng',
        subtitleTitle: 'English Full',
      );
      final tracks = [
        SubStreamModel.no(),
        _sub(1, 'eng', 'English Forced'),
        _sub(2, 'eng', 'English'),
      ];
      expect(fullPref.matchSubtitle(tracks)?.index, 2);

      const forcedPref = SeriesTrackPreference(
        subtitlesEnabled: true,
        subtitleLanguage: 'eng',
        subtitleTitle: 'English Forced',
      );
      expect(forcedPref.matchSubtitle(tracks)?.index, 1);
    });

    test('round-trips through JSON cleanly', () {
      const pref = SeriesTrackPreference(
        audioLanguage: 'jpn',
        audioTitle: 'Japanese 5.1',
        subtitlesEnabled: true,
        subtitleLanguage: 'eng',
        subtitleTitle: 'English Full',
      );
      final restored = SeriesTrackPreference.fromJson(pref.toJson());
      expect(restored.audioLanguage, 'jpn');
      expect(restored.audioTitle, 'Japanese 5.1');
      expect(restored.subtitlesEnabled, isTrue);
      expect(restored.subtitleLanguage, 'eng');
      expect(restored.subtitleTitle, 'English Full');
    });
  });
}
