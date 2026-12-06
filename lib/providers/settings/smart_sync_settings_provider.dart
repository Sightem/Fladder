import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/providers/shared_provider.dart';

/// Persisted preferences for smart offline download management.
class SmartSyncSettings {
  static const List<int> nextEpisodeCountOptions = <int>[0, 1, 3, 5];

  final bool autoDeleteWatchedDownloads;
  final int autoDownloadNextCount;

  const SmartSyncSettings({
    this.autoDeleteWatchedDownloads = false,
    this.autoDownloadNextCount = 0,
  });

  static int normalizeNextCount(int count) {
    return nextEpisodeCountOptions.contains(count) ? count : 0;
  }

  static String countLabel(int count) {
    return count <= 0 ? 'Off' : 'Next $count';
  }

  SmartSyncSettings copyWith({
    bool? autoDeleteWatchedDownloads,
    int? autoDownloadNextCount,
  }) {
    return SmartSyncSettings(
      autoDeleteWatchedDownloads: autoDeleteWatchedDownloads ?? this.autoDeleteWatchedDownloads,
      autoDownloadNextCount: autoDownloadNextCount != null
          ? normalizeNextCount(autoDownloadNextCount)
          : this.autoDownloadNextCount,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is SmartSyncSettings &&
        other.autoDeleteWatchedDownloads == autoDeleteWatchedDownloads &&
        other.autoDownloadNextCount == autoDownloadNextCount;
  }

  @override
  int get hashCode => Object.hash(autoDeleteWatchedDownloads, autoDownloadNextCount);
}

final smartSyncSettingsProvider = StateNotifierProvider<SmartSyncSettingsNotifier, SmartSyncSettings>((ref) {
  return SmartSyncSettingsNotifier(ref);
});

/// Manages persisted [SmartSyncSettings] backed by [sharedPreferencesProvider].
class SmartSyncSettingsNotifier extends StateNotifier<SmartSyncSettings> {
  static const String autoDeleteWatchedKey = 'smartSyncAutoDeleteWatched';
  static const String autoDownloadNextCountKey = 'smartSyncAutoDownloadNextCount';

  SmartSyncSettingsNotifier(this.ref) : super(_loadInitial(ref));

  final Ref ref;

  static SmartSyncSettings _loadInitial(Ref ref) {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final autoDelete = prefs.getBool(autoDeleteWatchedKey) ?? false;
      final nextCount = SmartSyncSettings.normalizeNextCount(prefs.getInt(autoDownloadNextCountKey) ?? 0);
      return SmartSyncSettings(
        autoDeleteWatchedDownloads: autoDelete,
        autoDownloadNextCount: nextCount,
      );
    } catch (_) {
      return const SmartSyncSettings();
    }
  }

  void setAutoDeleteWatchedDownloads(bool enabled) {
    if (state.autoDeleteWatchedDownloads == enabled) return;
    state = state.copyWith(autoDeleteWatchedDownloads: enabled);
    _persist();
  }

  void setAutoDownloadNextCount(int count) {
    final normalized = SmartSyncSettings.normalizeNextCount(count);
    if (state.autoDownloadNextCount == normalized) return;
    state = state.copyWith(autoDownloadNextCount: normalized);
    _persist();
  }

  void _persist() {
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      prefs.setBool(autoDeleteWatchedKey, state.autoDeleteWatchedDownloads);
      prefs.setInt(autoDownloadNextCountKey, state.autoDownloadNextCount);
    } catch (_) {}
  }
}
