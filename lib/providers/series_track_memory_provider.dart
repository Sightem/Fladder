import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/providers/shared_provider.dart';

class SeriesTrackPreference {
  final String? audioLanguage;
  final String? audioTitle;
  final bool? subtitlesEnabled;
  final String? subtitleLanguage;
  final String? subtitleTitle;

  const SeriesTrackPreference({
    this.audioLanguage,
    this.audioTitle,
    this.subtitlesEnabled,
    this.subtitleLanguage,
    this.subtitleTitle,
  });

  SeriesTrackPreference copyWith({
    String? audioLanguage,
    String? audioTitle,
    bool? subtitlesEnabled,
    String? subtitleLanguage,
    String? subtitleTitle,
  }) {
    return SeriesTrackPreference(
      audioLanguage: audioLanguage ?? this.audioLanguage,
      audioTitle: audioTitle ?? this.audioTitle,
      subtitlesEnabled: subtitlesEnabled ?? this.subtitlesEnabled,
      subtitleLanguage: subtitleLanguage ?? this.subtitleLanguage,
      subtitleTitle: subtitleTitle ?? this.subtitleTitle,
    );
  }

  Map<String, dynamic> toJson() => {
        'audioLanguage': ?audioLanguage,
        'audioTitle': ?audioTitle,
        'subtitlesEnabled': ?subtitlesEnabled,
        'subtitleLanguage': ?subtitleLanguage,
        'subtitleTitle': ?subtitleTitle,
      };

  factory SeriesTrackPreference.fromJson(Map<String, dynamic> json) {
    return SeriesTrackPreference(
      audioLanguage: json['audioLanguage'] as String?,
      audioTitle: json['audioTitle'] as String?,
      subtitlesEnabled: json['subtitlesEnabled'] as bool?,
      subtitleLanguage: json['subtitleLanguage'] as String?,
      subtitleTitle: json['subtitleTitle'] as String?,
    );
  }

  AudioStreamModel? matchAudio(List<AudioStreamModel> streams) {
    final lang = audioLanguage?.trim().toLowerCase() ?? '';
    final title = audioTitle?.trim().toLowerCase() ?? '';
    if (lang.isEmpty && title.isEmpty) return null;

    final available = streams.where((s) => s.index != AudioStreamModel.no().index).toList();
    if (available.isEmpty) return null;

    if (lang.isNotEmpty && title.isNotEmpty) {
      for (final stream in available) {
        if (stream.language.trim().toLowerCase() == lang && stream.displayTitle.trim().toLowerCase() == title) {
          return stream;
        }
      }
    }
    if (lang.isNotEmpty) {
      for (final stream in available) {
        if (stream.language.trim().toLowerCase() == lang) {
          return stream;
        }
      }
    }
    if (title.isNotEmpty) {
      for (final stream in available) {
        if (stream.displayTitle.trim().toLowerCase() == title) {
          return stream;
        }
      }
    }
    return null;
  }

  SubStreamModel? matchSubtitle(List<SubStreamModel> streams) {
    if (subtitlesEnabled == null) return null;
    if (subtitlesEnabled == false) return SubStreamModel.no();

    final lang = subtitleLanguage?.trim().toLowerCase() ?? '';
    final title = subtitleTitle?.trim().toLowerCase() ?? '';
    if (lang.isEmpty && title.isEmpty) return null;

    final available = streams.where((s) => s.index != SubStreamModel.no().index).toList();
    if (available.isEmpty) return null;

    if (lang.isNotEmpty && title.isNotEmpty) {
      for (final stream in available) {
        if (stream.language.trim().toLowerCase() == lang && stream.displayTitle.trim().toLowerCase() == title) {
          return stream;
        }
      }
    }

    final wantsForced = title.contains('forced');
    if (lang.isNotEmpty) {
      final langMatches = available.where((s) => s.language.trim().toLowerCase() == lang).toList();
      if (langMatches.isNotEmpty) {
        final forcedMatches =
            langMatches.where((s) => s.displayTitle.toLowerCase().contains('forced') == wantsForced).toList();
        return forcedMatches.isNotEmpty ? forcedMatches.first : langMatches.first;
      }
    }

    if (title.isNotEmpty) {
      for (final stream in available) {
        if (stream.displayTitle.trim().toLowerCase() == title) {
          return stream;
        }
      }
    }
    return null;
  }
}

final seriesTrackMemoryProvider =
    StateNotifierProvider<SeriesTrackMemoryNotifier, Map<String, SeriesTrackPreference>>((ref) {
  return SeriesTrackMemoryNotifier(ref);
});

class SeriesTrackMemoryNotifier extends StateNotifier<Map<String, SeriesTrackPreference>> {
  static const _prefsKey = 'seriesTrackMemoryV1';
  static const _maxEntries = 200;

  SeriesTrackMemoryNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static Map<String, SeriesTrackPreference> _loadInitial(Ref ref) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const {};
      final result = <String, SeriesTrackPreference>{};
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          result[entry.key] = SeriesTrackPreference.fromJson(entry.value as Map<String, dynamic>);
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  static String? seriesKeyFor(ItemBaseModel item) {
    if (item is EpisodeModel && item.parentId != null && item.parentId!.isNotEmpty) {
      return item.parentId;
    }
    return null;
  }

  SeriesTrackPreference? preferenceFor(ItemBaseModel item) {
    final key = seriesKeyFor(item);
    if (key == null) return null;
    return state[key];
  }

  void recordAudio(ItemBaseModel item, AudioStreamModel stream) {
    final key = seriesKeyFor(item);
    if (key == null || stream.index == AudioStreamModel.no().index) return;
    final current = state[key] ?? const SeriesTrackPreference();
    _put(
      key,
      current.copyWith(
        audioLanguage: stream.language,
        audioTitle: stream.displayTitle,
      ),
    );
  }

  void recordSubtitle(ItemBaseModel item, SubStreamModel stream) {
    final key = seriesKeyFor(item);
    if (key == null) return;
    final current = state[key] ?? const SeriesTrackPreference();
    final enabled = stream.index != SubStreamModel.no().index;
    _put(
      key,
      SeriesTrackPreference(
        audioLanguage: current.audioLanguage,
        audioTitle: current.audioTitle,
        subtitlesEnabled: enabled,
        subtitleLanguage: enabled ? stream.language : current.subtitleLanguage,
        subtitleTitle: enabled ? stream.displayTitle : current.subtitleTitle,
      ),
    );
  }

  void _put(String key, SeriesTrackPreference pref) {
    final next = Map<String, SeriesTrackPreference>.of(state);
    next.remove(key);
    next[key] = pref;
    while (next.length > _maxEntries) {
      next.remove(next.keys.first);
    }
    state = next;
    _persist(next);
  }

  void _persist(Map<String, SeriesTrackPreference> map) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final encoded = jsonEncode(map.map((key, value) => MapEntry(key, value.toJson())));
      prefs.setString(_prefsKey, encoded);
    } catch (_) {}
  }
}
