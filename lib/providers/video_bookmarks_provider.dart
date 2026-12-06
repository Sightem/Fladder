import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

class VideoBookmark {
  final String id;
  final int positionMs;
  final String label;
  final DateTime createdAt;
  final String? itemTitle;
  final String? subtitle;
  final String? imageUrl;

  const VideoBookmark({
    required this.id,
    required this.positionMs,
    required this.label,
    required this.createdAt,
    this.itemTitle,
    this.subtitle,
    this.imageUrl,
  });

  Duration get position => Duration(milliseconds: positionMs);

  Map<String, dynamic> toJson() => {
        'id': id,
        'positionMs': positionMs,
        'label': label,
        'createdAt': createdAt.toIso8601String(),
        if (itemTitle != null) 'itemTitle': itemTitle,
        if (subtitle != null) 'subtitle': subtitle,
        if (imageUrl != null) 'imageUrl': imageUrl,
      };

  factory VideoBookmark.fromJson(Map<String, dynamic> json) {
    return VideoBookmark(
      id: (json['id'] as String?) ?? '${json['positionMs'] ?? 0}',
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      label: (json['label'] as String?) ?? '',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      itemTitle: json['itemTitle'] as String?,
      subtitle: json['subtitle'] as String?,
      imageUrl: json['imageUrl'] as String?,
    );
  }
}

final videoBookmarksProvider = StateNotifierProvider<VideoBookmarksNotifier, Map<String, List<VideoBookmark>>>((ref) {
  final userId = ref.watch(userProvider.select((u) => u?.id));
  return VideoBookmarksNotifier(ref, userId: userId);
});

class VideoBookmarksNotifier extends StateNotifier<Map<String, List<VideoBookmark>>> {
  static const _legacyPrefsKey = 'videoBookmarksV1';

  VideoBookmarksNotifier(this.ref, {required this.userId}) : super(_loadInitial(ref, userId));

  final Ref ref;
  final String? userId;

  static String _storageKeyFor(String? userId) {
    if (userId == null || userId.isEmpty) return _legacyPrefsKey;
    return '${_legacyPrefsKey}_$userId';
  }

  static Map<String, List<VideoBookmark>> _loadInitial(Ref ref, String? userId) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final key = _storageKeyFor(userId);
      final raw = prefs.getString(key) ?? (userId == null || userId.isEmpty ? null : prefs.getString(_legacyPrefsKey));
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      final result = <String, List<VideoBookmark>>{};
      for (final entry in decoded.entries) {
        if (entry.value is List) {
          final items = (entry.value as List)
              .whereType<Map<String, dynamic>>()
              .map(VideoBookmark.fromJson)
              .toList()
            ..sort((a, b) => a.positionMs.compareTo(b.positionMs));
          if (items.isNotEmpty) {
            result[entry.key] = items;
          }
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  List<VideoBookmark> bookmarksFor(String? itemId) {
    if (itemId == null || itemId.isEmpty) return const [];
    return state[itemId] ?? const [];
  }

  void addBookmark(
    String itemId,
    Duration position, {
    String label = '',
    String? itemTitle,
    String? subtitle,
    String? imageUrl,
  }) {
    if (itemId.isEmpty) return;
    final now = DateTime.now();
    final bookmark = VideoBookmark(
      id: '${now.microsecondsSinceEpoch}_${position.inMilliseconds}',
      positionMs: position.inMilliseconds.clamp(0, 86400000),
      label: label.trim(),
      createdAt: now,
      itemTitle: itemTitle,
      subtitle: subtitle,
      imageUrl: imageUrl,
    );
    final updatedList = [...(state[itemId] ?? const <VideoBookmark>[]), bookmark]
      ..sort((a, b) => a.positionMs.compareTo(b.positionMs));
    final next = Map<String, List<VideoBookmark>>.of(state)..[itemId] = updatedList;
    state = next;
    _persist(next);
  }

  void removeBookmark(String itemId, String bookmarkId) {
    final existing = state[itemId];
    if (existing == null) return;
    final updated = existing.where((b) => b.id != bookmarkId).toList();
    final next = Map<String, List<VideoBookmark>>.of(state);
    if (updated.isEmpty) {
      next.remove(itemId);
    } else {
      next[itemId] = updated;
    }
    state = next;
    _persist(next);
  }

  void _persist(Map<String, List<VideoBookmark>> map) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final encoded = jsonEncode(
        map.map((key, list) => MapEntry(key, list.map((b) => b.toJson()).toList())),
      );
      prefs.setString(_storageKeyFor(userId), encoded);
    } catch (_) {}
  }
}

class AbLoopState {
  final Duration? pointA;
  final Duration? pointB;

  const AbLoopState({this.pointA, this.pointB});

  const AbLoopState.off()
      : pointA = null,
        pointB = null;

  bool get isActive => pointA != null && pointB != null && pointB! > pointA!;

  bool get hasAnyPoint => pointA != null || pointB != null;
}

final abLoopProvider = StateNotifierProvider<AbLoopNotifier, AbLoopState>((ref) {
  return AbLoopNotifier(ref);
});

class AbLoopNotifier extends StateNotifier<AbLoopState> {
  AbLoopNotifier(this.ref) : super(const AbLoopState.off());

  final Ref ref;

  void setPointA(Duration position) {
    final currentB = state.pointB;
    final validB = currentB != null && currentB > position ? currentB : null;
    state = AbLoopState(pointA: position, pointB: validB);
    ref.read(videoPlayerProvider).setAbLoop(
          state.isActive ? state.pointA : null,
          state.isActive ? state.pointB : null,
        );
  }

  void setPointB(Duration position) {
    final currentA = state.pointA;
    if (currentA != null && position < currentA) {
      state = AbLoopState(pointA: position, pointB: currentA);
    } else if (currentA != null && position == currentA) {
      state = AbLoopState(pointA: currentA, pointB: null);
    } else {
      state = AbLoopState(pointA: currentA ?? Duration.zero, pointB: position);
    }
    ref.read(videoPlayerProvider).setAbLoop(
          state.isActive ? state.pointA : null,
          state.isActive ? state.pointB : null,
        );
  }

  void clear() {
    if (!state.hasAnyPoint) return;
    state = const AbLoopState.off();
    ref.read(videoPlayerProvider).setAbLoop(null, null);
  }
}
