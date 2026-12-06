import 'package:flutter_test/flutter_test.dart';

import 'package:fladder/providers/video_bookmarks_provider.dart';

void main() {
  group('VideoBookmark & AbLoopState', () {
    test('VideoBookmark round-trips through JSON', () {
      final created = DateTime.utc(2026, 12, 5, 18, 30);
      final bm = VideoBookmark(
        id: 'bm-1',
        positionMs: 95000,
        label: 'Favorite scene',
        createdAt: created,
      );
      final restored = VideoBookmark.fromJson(bm.toJson());
      expect(restored.id, 'bm-1');
      expect(restored.position, const Duration(seconds: 95));
      expect(restored.label, 'Favorite scene');
      expect(restored.createdAt, created);
    });

    test('AbLoopState active only when B > A', () {
      expect(const AbLoopState.off().isActive, isFalse);
      expect(const AbLoopState(pointA: Duration(seconds: 10)).isActive, isFalse);
      expect(
        const AbLoopState(pointA: Duration(seconds: 20), pointB: Duration(seconds: 10)).isActive,
        isFalse,
      );
      expect(
        const AbLoopState(pointA: Duration(seconds: 10), pointB: Duration(seconds: 25)).isActive,
        isTrue,
      );
    });
  });
}
