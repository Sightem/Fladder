import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/jellyfin/enum_models.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/providers/settings/smart_sync_settings_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/util/smart_sync_helper.dart';

EpisodeModel _episode({
  required String id,
  int season = 1,
  required int episode,
  bool played = false,
  double progress = 0,
  ItemLocation location = ItemLocation.filesystem,
  bool? canDownload = true,
}) {
  return EpisodeModel(
    seriesName: 'Test Series',
    season: season,
    episode: episode,
    episodeEnd: null,
    location: location,
    name: 'Episode $episode',
    id: id,
    overview: const OverviewModel(),
    parentId: 'series-1',
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: null,
    userData: UserData(played: played, progress: progress),
    parentImages: null,
    mediaStreams: MediaStreamsModel(versionStreams: <VersionStreamModel>[]),
    canDownload: canDownload,
  );
}

void main() {
  group('SmartSyncSettings', () {
    test('defaults to auto-delete disabled and next count off', () {
      const settings = SmartSyncSettings();
      expect(settings.autoDeleteWatchedDownloads, isFalse);
      expect(settings.autoDownloadNextCount, 0);
      expect(SmartSyncSettings.countLabel(0), 'Off');
      expect(SmartSyncSettings.countLabel(3), 'Next 3');
    });

    test('normalizes invalid episode counts back to off', () {
      expect(SmartSyncSettings.normalizeNextCount(1), 1);
      expect(SmartSyncSettings.normalizeNextCount(3), 3);
      expect(SmartSyncSettings.normalizeNextCount(5), 5);
      expect(SmartSyncSettings.normalizeNextCount(99), 0);
      expect(SmartSyncSettings.normalizeNextCount(-2), 0);
    });

    test('persists and restores values via SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SmartSyncSettingsNotifier.autoDeleteWatchedKey: true,
        SmartSyncSettingsNotifier.autoDownloadNextCountKey: 3,
      });
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => prefs),
        ],
      );

      expect(container.read(smartSyncSettingsProvider).autoDeleteWatchedDownloads, isTrue);
      expect(container.read(smartSyncSettingsProvider).autoDownloadNextCount, 3);

      container.read(smartSyncSettingsProvider.notifier).setAutoDeleteWatchedDownloads(false);
      container.read(smartSyncSettingsProvider.notifier).setAutoDownloadNextCount(5);

      expect(prefs.getBool(SmartSyncSettingsNotifier.autoDeleteWatchedKey), isFalse);
      expect(prefs.getInt(SmartSyncSettingsNotifier.autoDownloadNextCountKey), 5);
    });
  });

  group('selectNextUnwatchedEpisodes', () {
    test('selects next unwatched episodes after watched episodes in season/episode order', () {
      final episodes = <EpisodeModel>[
        _episode(id: 's1e4', season: 1, episode: 4),
        _episode(id: 's1e1', season: 1, episode: 1, played: true),
        _episode(id: 's1e3', season: 1, episode: 3),
        _episode(id: 's1e2', season: 1, episode: 2, played: true),
        _episode(id: 's2e1', season: 2, episode: 1),
      ];

      final next = selectNextUnwatchedEpisodes(episodes, count: 3);
      expect(next.map((e) => e.id).toList(), <String>['s1e3', 's1e4', 's2e1']);
    });

    test('starts from an in-progress episode before queuing following episodes', () {
      final episodes = <EpisodeModel>[
        _episode(id: 's1e1', season: 1, episode: 1, played: true),
        _episode(id: 's1e2', season: 1, episode: 2, progress: 42.0),
        _episode(id: 's1e3', season: 1, episode: 3),
        _episode(id: 's1e4', season: 1, episode: 4),
      ];

      final next = selectNextUnwatchedEpisodes(episodes, count: 2);
      expect(next.map((e) => e.id).toList(), <String>['s1e2', 's1e3']);
    });

    test('skips specials unless includeSpecials is true and skips unavailable or excluded items', () {
      final episodes = <EpisodeModel>[
        _episode(id: 's0e1', season: 0, episode: 1),
        _episode(id: 's1e1', season: 1, episode: 1),
        _episode(id: 's1e2', season: 1, episode: 2, location: ItemLocation.virtual),
        _episode(id: 's1e3', season: 1, episode: 3, canDownload: false),
        _episode(id: 's1e4', season: 1, episode: 4),
        _episode(id: 's1e5', season: 1, episode: 5),
      ];

      final regularNext = selectNextUnwatchedEpisodes(
        episodes,
        count: 3,
        excludeEpisodeIds: <String>{'s1e1'},
      );
      expect(regularNext.map((e) => e.id).toList(), <String>['s1e4', 's1e5']);

      final specialsNext = selectNextUnwatchedEpisodes(
        episodes.where((e) => e.season == 0).toList(),
        count: 3,
        includeSpecials: true,
      );
      expect(specialsNext.map((e) => e.id).toList(), <String>['s0e1']);
    });

    test('returns empty list when count is zero or all episodes are watched', () {
      final episodes = <EpisodeModel>[
        _episode(id: 's1e1', season: 1, episode: 1, played: true),
      ];

      expect(selectNextUnwatchedEpisodes(episodes, count: 0), isEmpty);
      expect(selectNextUnwatchedEpisodes(episodes, count: 3), isEmpty);
    });
  });
}
