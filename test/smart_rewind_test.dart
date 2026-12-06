import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/providers/smart_rewind_provider.dart';

SubStreamModel _sub(int index, String language, {String displayTitle = ''}) {
  return SubStreamModel(
    name: displayTitle.isEmpty ? language : displayTitle,
    id: '$index',
    title: displayTitle,
    displayTitle: displayTitle,
    language: language,
    codec: 'subrip',
    isDefault: false,
    isExternal: false,
    index: index,
    supportsExternalStream: true,
  );
}

void main() {
  group('SmartRewindNotifier.pickBestSubtitle', () {
    test('returns null when only off track exists', () {
      expect(SmartRewindNotifier.pickBestSubtitle([SubStreamModel.no()]), isNull);
    });

    test('prefers user language and avoids forced track when full track exists', () {
      final tracks = [
        SubStreamModel.no(),
        _sub(1, 'spa', displayTitle: 'Spanish'),
        _sub(2, 'eng', displayTitle: 'English Forced'),
        _sub(3, 'eng', displayTitle: 'English Full'),
      ];
      final picked = SmartRewindNotifier.pickBestSubtitle(tracks, preferredLanguage: 'eng');
      expect(picked?.index, 3);
    });

    test('falls back to English when preferred language is absent', () {
      final tracks = [
        SubStreamModel.no(),
        _sub(1, 'jpn', displayTitle: 'Japanese'),
        _sub(2, 'eng', displayTitle: 'English'),
      ];
      final picked = SmartRewindNotifier.pickBestSubtitle(tracks, preferredLanguage: 'deu');
      expect(picked?.index, 2);
    });

    test('falls back to first available subtitle when neither preferred nor English exists', () {
      final tracks = [
        SubStreamModel.no(),
        _sub(4, 'fra', displayTitle: 'French'),
      ];
      final picked = SmartRewindNotifier.pickBestSubtitle(tracks, preferredLanguage: 'deu');
      expect(picked?.index, 4);
    });
  });
}
