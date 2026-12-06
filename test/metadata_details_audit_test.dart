import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/models/item_editing_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/providers/edit_item_provider.dart';
import 'package:fladder/providers/items/book_details_provider.dart';
import 'package:fladder/providers/items/identify_provider.dart';
import 'package:fladder/screens/details_screens/components/channel_program_item.dart';

BookModel _book(String id, String name) {
  return BookModel(
    id: id,
    name: name,
    parentName: 'Series',
    overview: const OverviewModel(),
    parentId: 'parent-1',
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: null,
    userData: const UserData(),
    canDownload: false,
    canDelete: false,
  );
}

void main() {
  group('Metadata Editor & ItemEditingModel', () {
    test('updateField preserves newly-added absent keys and keeps original json immutable', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final sub = container.listen(editItemProvider, (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(editItemProvider.notifier);
      final originalJson = <String, dynamic>{'Name': 'Original Title'};
      // Seed initial state simulating a loaded item without Overview/Genres keys.
      notifier.state = ItemEditingModel(
        json: Map<String, dynamic>.from(originalJson),
        editedJson: Map<String, dynamic>.from(originalJson),
      );

      await notifier.updateField(const MapEntry('Overview', 'Added overview text'));
      await notifier.updateField(const MapEntry('Genres', ['Sci-Fi', 'Drama']));
      await notifier.updateField(const MapEntry('Name', 'Updated Title'));

      final updated = container.read(editItemProvider);
      expect(updated.editedJson?['Overview'], 'Added overview text');
      expect(updated.editedJson?['Genres'], ['Sci-Fi', 'Drama']);
      expect(updated.editedJson?['Name'], 'Updated Title');

      // Original json must remain untouched.
      expect(updated.json?['Name'], 'Original Title');
      expect(updated.json?.containsKey('Overview'), isFalse);
      expect(updated.json?.containsKey('Genres'), isFalse);
    });

    test('ItemEditingModel.editAdvancedAbleFields handles null or missing LockedFields safely', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      late final Map<String, dynamic>? nullLockedResult;
      late final Map<String, dynamic>? missingLockedResult;

      final probeProvider = Provider<void>((ref) {
        final modelWithNullLocked = ItemEditingModel(
          editedJson: <String, dynamic>{
            'LockData': false,
            'LockedFields': null,
          },
        );
        nullLockedResult = modelWithNullLocked.editAdvancedAbleFields(ref);

        final modelWithMissingLocked = ItemEditingModel(
          editedJson: <String, dynamic>{
            'LockData': false,
          },
        );
        missingLockedResult = modelWithMissingLocked.editAdvancedAbleFields(ref);
      });

      container.read(probeProvider);

      expect(nullLockedResult, isNotNull);
      expect(nullLockedResult!['LockedFields'], isA<Map<EditorLockedFields, bool>>());
      expect(
        (nullLockedResult!['LockedFields'] as Map<EditorLockedFields, bool>).values.every((v) => v == false),
        isTrue,
      );

      expect(missingLockedResult, isNotNull);
      expect(missingLockedResult!['LockedFields'], isA<Map<EditorLockedFields, bool>>());
    });

    test('EditingImageModel.ratio handles zero width/height without NaN or Infinity', () {
      final zeroBoth = EditingImageModel(providerName: 'test', width: 0, height: 0);
      final zeroHeight = EditingImageModel(providerName: 'test', width: 100, height: 0);
      final zeroWidth = EditingImageModel(providerName: 'test', width: 0, height: 100);

      for (final img in [zeroBoth, zeroHeight, zeroWidth]) {
        expect(img.ratio.isFinite, isTrue);
        expect(img.ratio.isNaN, isFalse);
        expect(img.ratio, 1.0);
      }
    });

    test('EditItemsProvider.setImage surfaces upload failures instead of swallowing them', () async {
      final selected = EditingImageModel(
        providerName: 'custom',
        url: 'https://example.com/poster.jpg',
        type: ImageType.primary,
      );
      final editImages = EditItemsProvider(selected: selected);

      final failError = await editImages.setImage(
        ImageType.primary,
        uploadData: (_) async => null,
        uploadUrl: (_) async => Response(http.Response('Server Error', 500), null, error: 'Server Error'),
      );
      expect(failError, isNotNull);

      final okError = await editImages.setImage(
        ImageType.primary,
        uploadData: (_) async => null,
        uploadUrl: (_) async => Response(http.Response('', 204), null),
      );
      expect(okError, isNull);
    });

    test('IdentifyNotifier.clearFields does not crash on initial const {} keys map', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final sub = container.listen(identifyProvider('item-1'), (_, _) {});
      addTearDown(sub.close);

      final notifier = container.read(identifyProvider('item-1').notifier);
      expect(() => notifier.clearFields(), returnsNormally);
      expect(container.read(identifyProvider('item-1')).keys, isEmpty);

      notifier.updateKey(const MapEntry('Imdb', 'tt1234567'));
      expect(container.read(identifyProvider('item-1')).keys['Imdb'], 'tt1234567');

      notifier.clearFields();
      expect(container.read(identifyProvider('item-1')).keys['Imdb'], '');
    });
  });

  group('BookProviderModel chapter navigation', () {
    final b1 = _book('1', 'Chapter 1');
    final b2 = _book('2', 'Chapter 2');
    final b3 = _book('3', 'Chapter 3');
    final missing = _book('999', 'Unrelated');

    test('returns null when currentBook is null or chapters is empty', () {
      final empty = BookProviderModel(chapters: const []);
      expect(empty.nextChapter(null), isNull);
      expect(empty.previousChapter(null), isNull);
      expect(empty.nextChapter(b1), isNull);
      expect(empty.previousChapter(b1), isNull);

      final populated = BookProviderModel(chapters: [b1, b2]);
      expect(populated.nextChapter(null), isNull);
      expect(populated.previousChapter(null), isNull);
    });

    test('returns null when currentBook is not in chapters (no RangeError)', () {
      final model = BookProviderModel(chapters: [b1, b2, b3]);
      expect(model.nextChapter(missing), isNull);
      expect(model.previousChapter(missing), isNull);
    });

    test('handles single-chapter book cleanly', () {
      final single = BookProviderModel(chapters: [b1]);
      expect(single.nextChapter(b1), isNull);
      expect(single.previousChapter(b1), isNull);
    });

    test('handles boundary and middle chapters accurately', () {
      final model = BookProviderModel(chapters: [b1, b2, b3]);

      expect(model.previousChapter(b1), isNull);
      expect(model.nextChapter(b1), b2);

      expect(model.previousChapter(b2), b1);
      expect(model.nextChapter(b2), b3);

      expect(model.previousChapter(b3), b2);
      expect(model.nextChapter(b3), isNull);
    });
  });

  group('ChannelProgramItem getTimeRemainingInPercentage', () {
    test('returns finite 0.0 (not NaN) when start == end or end < start', () {
      final now = DateTime.now().toUtc();
      final zeroDuration = getTimeRemainingInPercentage(now, now);
      expect(zeroDuration.isNaN, isFalse);
      expect(zeroDuration.isFinite, isTrue);
      expect(zeroDuration, 0.0);

      final negativeDuration = getTimeRemainingInPercentage(
        now.add(const Duration(minutes: 10)),
        now.subtract(const Duration(minutes: 10)),
      );
      expect(negativeDuration.isNaN, isFalse);
      expect(negativeDuration.isFinite, isTrue);
      expect(negativeDuration, 0.0);
    });

    test('returns 0.0 before start, 1.0 after end, and fraction in (0, 1) while active', () {
      final now = DateTime.now().toUtc();
      expect(
        getTimeRemainingInPercentage(now.add(const Duration(hours: 1)), now.add(const Duration(hours: 2))),
        0.0,
      );
      expect(
        getTimeRemainingInPercentage(now.subtract(const Duration(hours: 2)), now.subtract(const Duration(hours: 1))),
        1.0,
      );

      final active = getTimeRemainingInPercentage(
        now.subtract(const Duration(minutes: 30)),
        now.add(const Duration(minutes: 30)),
      );
      expect(active.isFinite, isTrue);
      expect(active, greaterThan(0.0));
      expect(active, lessThan(1.0));
    });
  });
}
