import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/providers/settings/smart_sync_settings_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/item_actions.dart';

/// Selects up to [count] upcoming unwatched, available episodes starting from
/// the current playback/watch position in [episodes].
List<EpisodeModel> selectNextUnwatchedEpisodes(
  List<EpisodeModel> episodes, {
  required int count,
  Set<String> excludeEpisodeIds = const <String>{},
  bool includeSpecials = false,
}) {
  if (count <= 0 || episodes.isEmpty) return const <EpisodeModel>[];

  final available = episodes
      .where(
        (episode) => episode.status == EpisodeStatus.available && (includeSpecials || episode.season > 0),
      )
      .toList()
    ..sort((a, b) {
      final seasonCompare = a.season.compareTo(b.season);
      if (seasonCompare != 0) return seasonCompare;
      return a.episode.compareTo(b.episode);
    });

  if (available.isEmpty) return const <EpisodeModel>[];

  final lastProgressIndex = available.lastIndexWhere((e) => e.userData.progress != 0);
  final lastPlayedIndex = available.lastIndexWhere((e) => e.userData.played);
  final lastWatchedIndex = math.max(lastProgressIndex, lastPlayedIndex);

  var startIndex = 0;
  if (lastWatchedIndex >= 0) {
    final last = available[lastWatchedIndex];
    startIndex = (!last.userData.played && last.userData.progress != 0) ? lastWatchedIndex : lastWatchedIndex + 1;
  }

  if (startIndex >= available.length) {
    return const <EpisodeModel>[];
  }

  return available
      .sublist(startIndex)
      .where(
        (episode) =>
            !episode.userData.played &&
            episode.canDownload != false &&
            !excludeEpisodeIds.contains(episode.id),
      )
      .take(count)
      .toList();
}

/// Queues the next [count] unwatched episodes using [SyncNotifier.addSyncItem].
Future<void> queueNextUnwatchedEpisodes(
  BuildContext context,
  WidgetRef ref,
  List<EpisodeModel> episodes, {
  required int count,
  bool includeSpecials = false,
}) async {
  if (kIsWeb || count <= 0) return;

  final syncNotifier = ref.read(syncProvider.notifier);
  final candidates = selectNextUnwatchedEpisodes(
    episodes,
    count: episodes.length,
    includeSpecials: includeSpecials,
  );

  final targets = <EpisodeModel>[];
  for (final episode in candidates) {
    if (targets.length >= count) break;
    final activeTask = ref.read(downloadTasksProvider(episode.id));
    if (activeTask.hasDownload) continue;
    final syncedItem = await syncNotifier.getSyncedItem(episode.id);
    if (syncedItem != null && syncedItem.videoFile.existsSync()) continue;
    targets.add(episode);
  }

  if (!context.mounted) return;

  if (targets.isEmpty) {
    FladderSnack.show('No unwatched episodes available to download.', context: context);
    return;
  }

  for (final episode in targets) {
    if (!context.mounted) break;
    await syncNotifier.addSyncItem(context, episode);
    if (syncNotifier.saveDirectory == null) {
      break;
    }
  }
}

/// Prompts the user to pick how many upcoming unwatched episodes to download.
Future<int?> showNextEpisodesCountPicker(BuildContext context) async {
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Download next unwatched episodes'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (final count in SmartSyncSettings.nextEpisodeCountOptions.where((value) => value > 0))
            ListTile(
              leading: const Icon(IconsaxPlusLinear.arrow_down_2),
              title: Text('Next $count ${count == 1 ? 'episode' : 'episodes'}'),
              onTap: () => Navigator.of(dialogContext).pop(count),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.localized.cancel),
        ),
      ],
    ),
  );
}

/// Builds a quick-download chip button when [autoDownloadNextCount] is active
/// and unwatched downloadable episodes remain.
Widget? buildSmartDownloadNextButton(
  BuildContext context,
  WidgetRef ref, {
  required List<EpisodeModel> episodes,
  bool includeSpecials = false,
}) {
  if (kIsWeb) return null;
  final canDownload = ref.watch(userProvider.select((value) => value?.canDownload ?? false));
  if (!canDownload) return null;

  final configuredCount = ref.watch(smartSyncSettingsProvider.select((value) => value.autoDownloadNextCount));
  if (configuredCount <= 0) return null;

  final candidates = selectNextUnwatchedEpisodes(
    episodes,
    count: configuredCount,
    includeSpecials: includeSpecials,
  );
  if (candidates.isEmpty) return null;

  return Tooltip(
    message: 'Download next ${candidates.length} unwatched',
    child: ActionChip(
      avatar: const Icon(IconsaxPlusLinear.arrow_down_2, size: 18),
      label: Text('Next ${candidates.length}'),
      onPressed: () => queueNextUnwatchedEpisodes(
        context,
        ref,
        episodes,
        count: configuredCount,
        includeSpecials: includeSpecials,
      ),
    ),
  );
}

/// Builds a menu [ItemAction] for downloading the next N unwatched episodes.
ItemAction? buildSmartDownloadNextAction(
  BuildContext context,
  WidgetRef ref, {
  required List<EpisodeModel> episodes,
  bool includeSpecials = false,
}) {
  if (kIsWeb) return null;
  final canDownload = ref.read(userProvider.select((value) => value?.canDownload ?? false));
  if (!canDownload) return null;

  final configuredCount = ref.read(smartSyncSettingsProvider).autoDownloadNextCount;
  final probeCount = configuredCount > 0 ? configuredCount : 1;
  final hasCandidates = selectNextUnwatchedEpisodes(
    episodes,
    count: probeCount,
    includeSpecials: includeSpecials,
  ).isNotEmpty;
  if (!hasCandidates) return null;

  return ItemActionButton(
    icon: const Icon(IconsaxPlusLinear.arrow_down_2),
    label: Text(
      configuredCount > 0
          ? 'Download next $configuredCount unwatched'
          : 'Download next unwatched...',
    ),
    action: () async {
      final count = configuredCount > 0 ? configuredCount : await showNextEpisodesCountPicker(context);
      if (count == null || !context.mounted) return;
      await queueNextUnwatchedEpisodes(
        context,
        ref,
        episodes,
        count: count,
        includeSpecials: includeSpecials,
      );
    },
  );
}
