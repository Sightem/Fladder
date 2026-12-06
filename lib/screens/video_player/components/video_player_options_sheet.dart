import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/playback/direct_playback_model.dart';
import 'package:fladder/models/playback/offline_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/playback/transcode_playback_model.dart';
import 'package:fladder/models/playback/tv_playback_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/audio_enhancement_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/series_track_memory_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/sleep_timer_provider.dart';
import 'package:fladder/providers/smart_rewind_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_bookmarks_provider.dart';
import 'package:fladder/providers/video_picture_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/collections/add_to_collection.dart';
import 'package:fladder/screens/metadata/info_screen.dart';
import 'package:fladder/screens/playlists/add_to_playlists.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/video_player/components/video_player_audio_enhancement_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_bookmarks_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_chapters.dart';
import 'package:fladder/screens/video_player/components/video_player_picture_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_quality_controls.dart';
import 'package:fladder/screens/video_player/components/video_player_queue.dart';
import 'package:fladder/screens/video_player/components/video_player_sleep_timer_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_subtitle_search_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_sync_dialog.dart';
import 'package:fladder/screens/video_player/components/video_subtitle_controls.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/device_orientation_extension.dart';
import 'package:fladder/util/external_player_launcher.dart';
import 'package:fladder/util/list_padding.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/map_bool_helper.dart';
import 'package:fladder/util/refresh_state.dart';
import 'package:fladder/util/string_extensions.dart';
import 'package:fladder/widgets/shared/enum_selection.dart';
import 'package:fladder/widgets/shared/fladder_slider.dart';
import 'package:fladder/widgets/shared/item_actions.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';
import 'package:fladder/widgets/shared/spaced_list_tile.dart';
import 'package:fladder/wrappers/pip_manager.dart';

Future<bool> enterPlayerPip(BuildContext context, WidgetRef ref) async {
  bool started = false;
  try {
    started = await ref.read(pipManagerProvider).enter();
  } catch (_) {
    started = false;
  }
  if (!started && context.mounted) {
    FladderSnack.show(context.localized.pictureInPictureNotSupported, context: context);
  }
  return started;
}

Future<void> showVideoPlayerOptions(BuildContext context, Function() minimizePlayer) {
  final parentContext = context;
  return showBottomSheetPill(
    context: context,
    content: (sheetContext, scrollController) {
      return VideoOptions(
        parentContext: parentContext,
        controller: scrollController,
        minimizePlayer: minimizePlayer,
      );
    },
  );
}

class VideoOptions extends ConsumerStatefulWidget {
  final BuildContext? parentContext;
  final ScrollController controller;
  final Function() minimizePlayer;
  const VideoOptions({
    this.parentContext,
    required this.controller,
    required this.minimizePlayer,
    super.key,
  });

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _VideoOptionsMobileState();
}

class _VideoOptionsMobileState extends ConsumerState<VideoOptions> {
  late int page = 0;

  @override
  Widget build(BuildContext context) {
    final currentItem = ref.watch(playBackModel.select((value) => value?.item));
    final videoSettings = ref.watch(videoPlayerSettingsProvider);
    final currentMediaStreams = ref.watch(playBackModel.select((value) => value?.mediaStreams));
    final bitRateOptions = ref.watch(playBackModel.select((value) => value?.bitRateOptions));
    final chapters = ref.watch(playBackModel.select((value) => value?.chapters)) ?? [];
    final sleepTimer = ref.watch(sleepTimerProvider);
    final audioEnhancement = ref.watch(audioEnhancementProvider);
    final isLibMpv = ref.watch(videoPlayerProvider.select((value) => value.backend)) == PlayerOptions.libMPV;
    final audioDelay = ref.watch(audioDelayOffsetProvider);
    final subOffset = ref.watch(subtitleTimingOffsetProvider);
    final syncSummary = () {
      final parts = <String>[
        if (audioDelay != Duration.zero) 'A ${audioDelay.inMilliseconds > 0 ? '+' : ''}${audioDelay.inMilliseconds}ms',
        if (subOffset != Duration.zero) 'S ${subOffset.inMilliseconds > 0 ? '+' : ''}${subOffset.inMilliseconds}ms',
      ];
      return parts.isEmpty ? '0 ms' : parts.join(' • ');
    }();

    BuildContext dialogHostContext() {
      final parent = widget.parentContext;
      if (parent != null && parent.mounted) return parent;
      return context;
    }

    Widget mainPage() {
      return ListView(
        key: const Key("mainPage"),
        shrinkWrap: true,
        controller: widget.controller,
        children: [
          InkWell(
            onTap: () => setState(() => page = 2),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      currentItem?.title ?? "",
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Opacity(opacity: 0.35, child: Icon(Icons.info_outline_rounded))
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          if (pipPlatformSupported && MediaQuery.orientationOf(context) == Orientation.portrait &&
              AdaptiveLayout.layoutOf(context) == ViewSize.phone)
            ListTile(
              leading: const Icon(IconsaxPlusLinear.screenmirroring),
              title: Text(context.localized.pictureInPictureTitle),
              onTap: () async {
                final started = await enterPlayerPip(context, ref);
                if (started && context.mounted) Navigator.of(context).pop();
              },
            ),
          if (!AdaptiveLayout.of(context).isDesktop)
            ListTile(
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(flex: 1, child: Text(context.localized.screenBrightness)),
                  Flexible(
                    child: Row(
                      children: [
                        Flexible(
                          child: Opacity(
                            opacity: videoSettings.screenBrightness == null ? 0.5 : 1,
                            child: Slider(
                              value: videoSettings.screenBrightness ?? 1.0,
                              min: 0,
                              max: 1,
                              onChanged: (value) =>
                                  ref.read(videoPlayerSettingsProvider.notifier).setScreenBrightness(value),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => ref.read(videoPlayerSettingsProvider.notifier).setScreenBrightness(null),
                          icon: Opacity(
                            opacity: videoSettings.screenBrightness != null ? 0.5 : 1,
                            child: Icon(
                              IconsaxPlusBold.autobrightness,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        )
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SpacedListTile(
            title: Text(context.localized.subtitles),
            content: Text(currentMediaStreams?.currentSubStream?.label(context) ?? context.localized.off),
            onTap: (currentMediaStreams?.subStreams.isNotEmpty == true ||
                    ref.watch(playBackModel) is! OfflinePlaybackModel)
                ? () => showSubSelection(context)
                : null,
          ),
          if (isLibMpv && currentMediaStreams?.subStreams.isNotEmpty == true)
            SpacedListTile(
              title: const Text("Secondary subtitle"),
              content: Text(ref.watch(secondarySubtitleProvider)?.label(context) ?? context.localized.off),
              onTap: () => showSecondarySubSelection(context),
            ),
          SpacedListTile(
            title: Text(context.localized.audio(1)),
            content: Text(currentMediaStreams?.currentAudioStream?.label(context) ?? context.localized.off),
            onTap: currentMediaStreams?.audioStreams.isNotEmpty == true ? () => showAudioSelection(context) : null,
          ),
          if (chapters.isNotEmpty)
            SpacedListTile(
              title: Text(context.localized.chapter(chapters.length)),
              content: Text(
                chapters
                        .getChapterFromDuration(ref.watch(mediaPlaybackProvider.select((value) => value.position)))
                        ?.name ??
                    "${chapters.length}",
              ),
              onTap: () {
                final host = dialogHostContext();
                final player = ref.read(videoPlayerProvider);
                final currentPosition = ref.read(mediaPlaybackProvider).position;
                Navigator.of(context).pop();
                if (!host.mounted) return;
                showPlayerChapterDialogue(
                  host,
                  chapters: chapters,
                  currentPosition: currentPosition,
                  onChapterTapped: (chapter) => player.seek(chapter.startPosition),
                );
              },
            ),
          SpacedListTile(
            title: const Text("What did they say?"),
            content: const Text("-10s + temp subs"),
            onTap: () {
              Navigator.of(context).pop();
              ref.read(smartRewindProvider.notifier).trigger();
            },
          ),
          SpacedListTile(
            title: const Text("Bookmarks & A-B loop"),
            content: Text(() {
              final count = ref.watch(videoBookmarksProvider)[currentItem?.id]?.length ?? 0;
              final loopActive = ref.watch(abLoopProvider).isActive;
              if (loopActive && count > 0) return 'A-B • $count';
              if (loopActive) return 'A-B';
              return count > 0 ? '$count' : 'None';
            }()),
            onTap: () {
              final host = dialogHostContext();
              Navigator.of(context).pop();
              if (!host.mounted) return;
              showVideoBookmarksDialog(host);
            },
          ),
          SpacedListTile(
            title: const Text("Sleep timer"),
            content: Text(sleepTimer.fullLabel),
            onTap: () {
              final host = dialogHostContext();
              Navigator.of(context).pop();
              if (!host.mounted) return;
              showSleepTimerDialog(host);
            },
          ),
          if (isLibMpv)
            SpacedListTile(
              title: const Text("Picture & filters"),
              content: Text(ref.watch(videoPictureProvider).summaryLabel),
              onTap: () {
                final host = dialogHostContext();
                Navigator.of(context).pop();
                if (!host.mounted) return;
                showVideoPictureDialog(host);
              },
            ),
          if (isLibMpv)
            SpacedListTile(
              title: const Text("Audio enhancement"),
              content: Text(audioEnhancement.summaryLabel),
              onTap: () {
                final host = dialogHostContext();
                Navigator.of(context).pop();
                if (!host.mounted) return;
                showAudioEnhancementDialog(host);
              },
            ),
          if (isLibMpv)
            SpacedListTile(
              title: const Text("Audio & subtitle sync"),
              content: Text(syncSummary),
              onTap: () {
                final host = dialogHostContext();
                Navigator.of(context).pop();
                if (!host.mounted) return;
                showAudioSubtitleSyncDialog(host);
              },
            ),
          if (isLibMpv)
            SwitchListTile(
              title: const Text("Audio-only mode"),
              subtitle: const Text("Disables video decoding to save battery"),
              value: ref.watch(audioOnlyModeProvider),
              onChanged: (value) {
                final enabled = value == true;
                ref.read(audioOnlyModeProvider.notifier).state = enabled;
                ref.read(videoPlayerProvider).setAudioOnlyMode(enabled);
              },
            ),
          SwitchListTile(
            title: const Text("Stats for nerds"),
            value: ref.watch(statsOverlayVisibleProvider),
            onChanged: (value) {
              ref.read(statsOverlayVisibleProvider.notifier).state = value == true;
            },
          ),
          if (currentItem != null && resolveDirectStreamUrl(ref, currentItem) != null)
            SpacedListTile(
              title: const Text("Open in external player"),
              content: const Icon(IconsaxPlusLinear.export_1, size: 20),
              onTap: () async {
                await ref.read(videoPlayerProvider).pause();
                if (context.mounted) {
                  await showExternalPlayerPicker(context, ref, currentItem);
                }
              },
            ),
          if (!AdaptiveLayout.of(context).isDesktop)
            SpacedListTile(
              title: const Text("Lock controls"),
              content: const Icon(IconsaxPlusLinear.lock_1, size: 20),
              onTap: () {
                Navigator.of(context).pop();
                ref.read(videoPlayerLockedProvider.notifier).state = true;
              },
            ),
          ListTile(
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: EnumSelection(
                    label: Text(context.localized.scale),
                    current: videoSettings.videoFit.name.toUpperCaseSplit(),
                    itemBuilder: (context) => BoxFit.values
                        .map((value) => ItemActionButton(
                              label: Text(value.name.toUpperCaseSplit()),
                              action: () => ref.read(videoPlayerSettingsProvider.notifier).setFitType(value),
                            ))
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            title: Text(context.localized.playerSettingsAmbientBlurTitle),
            value: videoSettings.ambientBlur,
            onChanged: (value) {
              ref.read(videoPlayerSettingsProvider.notifier).setAmbientBlur(value == true);
            },
          ),
          if (!AdaptiveLayout.of(context).isDesktop)
            ListTile(
              onTap: () => ref.read(videoPlayerSettingsProvider.notifier).setFillScreen(!videoSettings.fillScreen),
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(context.localized.videoScalingFill),
                  ),
                  const Spacer(),
                  Switch(
                    value: videoSettings.fillScreen,
                    onChanged: (value) => ref.read(videoPlayerSettingsProvider.notifier).setFillScreen(value),
                  )
                ],
              ),
            ),
          if (!AdaptiveLayout.of(context).isDesktop && !kIsWeb)
            SpacedListTile(
              title: Text(context.localized.playerSettingsOrientationTitle),
              onTap: () => showOrientationOptions(context, ref),
            ),
          ListTile(
            onTap: () {
              final host = dialogHostContext();
              Navigator.of(context).pop();
              if (!host.mounted) return;
              showPlaybackSpeed(host);
            },
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Expanded(
                  flex: 3,
                  child: Text(context.localized.playbackRate),
                ),
                const Spacer(),
                Text("x${ref.watch(playbackRateProvider)}")
              ],
            ),
          ),
          if (bitRateOptions?.isNotEmpty == true)
            ListTile(
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(context.localized.qualityOptionsTitle),
                  ),
                  const Spacer(),
                  Text(bitRateOptions?.enabledFirst.keys.firstOrNull?.label(context) ?? "")
                ],
              ),
              onTap: () {
                final host = dialogHostContext();
                Navigator.of(context).pop();
                if (!host.mounted) return;
                openQualityOptions(host);
              },
            )
        ],
      );
    }

    Widget playbackSettings() {
      final playbackState = ref.watch(playBackModel);
      return ListView(
        key: const Key("PlaybackSettings"),
        shrinkWrap: true,
        controller: widget.controller,
        children: [
          navTitle(context.localized.playBackSettings, null),
          if (playbackState?.queue.isNotEmpty == true)
            ListTile(
              leading: const Icon(Icons.video_collection_rounded),
              title: const Text("Show queue"),
              onTap: () {
                Navigator.of(context).pop();
                ref.read(videoPlayerProvider).pause();
                showFullScreenItemQueue(
                  context,
                  items: playbackState?.queue ?? [],
                  currentItem: playbackState?.item,
                  onSectionReorder: (section, oldIndex, newIndex) {
                    return ref.read(videoPlayerProvider.notifier).reorderAudioQueueSection(
                          section,
                          oldIndex,
                          newIndex,
                        );
                  },
                  playSelected: playbackState?.isAudioPlayback == true
                      ? ref.read(videoPlayerProvider.notifier).playAudioQueueItem
                      : (selected) => ref.read(playbackModelHelper).loadNewVideo(selected),
                );
              },
            )
        ],
      );
    }

    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: switch (page) {
              1 => playbackSettings(),
              2 => itemInfo(currentItem, context),
              _ => mainPage(),
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  ListView itemInfo(ItemBaseModel? currentItem, BuildContext context) {
    return ListView(
      shrinkWrap: true,
      controller: widget.controller,
      children: [
        navTitle(currentItem?.title, currentItem?.subTextShort(context.localized)),
        if (currentItem != null) ...{
          if (currentItem is EpisodeModel)
            ListTile(
              onTap: () {
                Navigator.of(context).pop();
                widget.minimizePlayer();
                currentItem.parentBaseModel.navigateTo(context);
              },
              title: Text(context.localized.openShow),
            ),
          ListTile(
            onTap: () async {
              Navigator.of(context).pop();
              widget.minimizePlayer();
              await currentItem.navigateTo(context);
            },
            title: Text(context.localized.showDetails),
          ),
          if (currentItem.type != FladderItemType.boxset)
            ListTile(
              onTap: () async {
                await addItemToCollection(context, [currentItem]);
                if (context.mounted) {
                  context.refreshData();
                }
              },
              title: Text(context.localized.addToCollection),
            ),
          if (currentItem.type != FladderItemType.playlist)
            ListTile(
              onTap: () async {
                await addItemToPlaylist(context, [currentItem]);
                if (context.mounted) {
                  context.refreshData();
                }
              },
              title: Text(context.localized.addToPlaylist),
            ),
          ListTile(
            onTap: () async {
              final response = await ref
                  .read(userProvider.notifier)
                  .setAsFavorite(!(currentItem.userData.isFavourite == true), currentItem.id);
              final newItem = currentItem.copyWith(userData: response?.body);
              final playbackModel = switch (ref.read(playBackModel)) {
                DirectPlaybackModel value => value.copyWith(item: newItem),
                TranscodePlaybackModel value => value.copyWith(item: newItem),
                OfflinePlaybackModel value => value.copyWith(item: newItem),
                TvPlaybackModel value => value.copyWith(item: newItem),
                _ => null
              };
              if (playbackModel != null) {
                ref.read(playBackModel.notifier).update((state) => playbackModel);
              }
              if (context.mounted) {
                Navigator.of(context).pop();
              }
            },
            title: Text(currentItem.userData.isFavourite == true
                ? context.localized.removeAsFavorite
                : context.localized.addAsFavorite),
          ),
          ListTile(
            onTap: () {
              Navigator.of(context).pop();
              showInfoScreen(context, currentItem);
            },
            title: Text(context.localized.info),
          ),
        }
      ],
    );
  }

  Widget navTitle(String? title, String? subText) {
    return Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 8),
            BackButton(
              onPressed: () => setState(() => page = 0),
            ),
            const SizedBox(width: 16),
            Column(
              children: [
                if (title != null)
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                if (subText != null)
                  Text(
                    subText,
                    style: Theme.of(context).textTheme.titleMedium,
                  )
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 12),
      ],
    );
  }
}

Future<void> showSecondarySubSelection(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) {
      return Consumer(
        builder: (context, ref, child) {
          final playbackModel = ref.watch(playBackModel);
          final player = ref.watch(videoPlayerProvider);
          final selectedSecondary = ref.watch(secondarySubtitleProvider);
          final selectedIndex = selectedSecondary?.index ?? -1;
          return SimpleDialog(
            contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
            title: const Text('Secondary subtitle (top)'),
            children: playbackModel?.subStreams?.map(
              (subModel) {
                final isSelected = selectedIndex == subModel.index;
                return ListTile(
                  title: Text(subModel.label(context)),
                  tileColor: isSelected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.3) : null,
                  subtitle: subModel.language.isNotEmpty
                      ? Opacity(opacity: 0.6, child: Text(subModel.language.capitalize()))
                      : null,
                  onTap: () async {
                    final picked = subModel.index == -1 ? null : subModel;
                    ref.read(secondarySubtitleProvider.notifier).state = picked;
                    await player.setSecondarySubtitleTrack(picked, playbackModel);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
                );
              },
            ).toList(),
          );
        },
      );
    },
  );
}

Future<void> showSubSelection(BuildContext context) {
  return showDialog(
    context: context,
    builder: (context) {
      return Consumer(
        builder: (context, ref, child) {
          final playbackModel = ref.watch(playBackModel);
          final player = ref.watch(videoPlayerProvider);
          return SimpleDialog(
            contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
            title: Row(
              children: [
                Text(context.localized.subtitle),
                const Spacer(),
                if (playbackModel is! OfflinePlaybackModel)
                  IconButton.outlined(
                    tooltip: 'Search & download subtitles',
                    onPressed: () {
                      Navigator.pop(context);
                      showSubtitleSearchDialog(context);
                    },
                    icon: const Icon(IconsaxPlusLinear.search_normal_1),
                  ),
                const SizedBox(width: 6),
                if (player.backend == PlayerOptions.libMPV || player.backend == PlayerOptions.libMDK)
                  IconButton.outlined(
                      onPressed: () {
                        Navigator.pop(context);
                        showSubtitleControls(
                          context: context,
                          label: context.localized.subtitleConfiguration,
                        );
                      },
                      icon: const Icon(Icons.display_settings_rounded))
              ],
            ),
            children: playbackModel?.subStreams?.mapIndexed(
              (index, subModel) {
                final selected = playbackModel.mediaStreams?.defaultSubStreamIndex == subModel.index;
                return ListTile(
                  title: Text(subModel.label(context)),
                  tileColor: selected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.3) : null,
                  subtitle: subModel.language.isNotEmpty
                      ? Opacity(opacity: 0.6, child: Text(subModel.language.capitalize()))
                      : null,
                  onTap: () async {
                    ref.read(smartRewindProvider.notifier).clear();
                    ref.read(seriesTrackMemoryProvider.notifier).recordSubtitle(playbackModel.item, subModel);
                    final newModel = await playbackModel.setSubtitle(subModel, player);
                    ref.read(playBackModel.notifier).update((state) => newModel);
                    if (newModel != null) {
                      await ref.read(playbackModelHelper).shouldReload(newModel);
                    }
                  },
                );
              },
            ).toList(),
          );
        },
      );
    },
  );
}

Future<void> showAudioSelection(BuildContext context) {
  return showDialog(
    context: context,
    builder: (context) {
      return Consumer(
        builder: (context, ref, child) {
          final playbackModel = ref.watch(playBackModel);
          final player = ref.watch(videoPlayerProvider);
          return SimpleDialog(
            contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
            title: Row(
              children: [
                Text(context.localized.audio(1)),
              ],
            ),
            children: playbackModel?.audioStreams?.mapIndexed(
              (index, audioStream) {
                final selected = playbackModel.mediaStreams?.defaultAudioStreamIndex == audioStream.index;
                return ListTile(
                    title: Text(audioStream.label(context)),
                    tileColor: selected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.3) : null,
                    subtitle: audioStream.language.isNotEmpty
                        ? Opacity(opacity: 0.6, child: Text(audioStream.language.capitalize()))
                        : null,
                    onTap: () async {
                      ref.read(seriesTrackMemoryProvider.notifier).recordAudio(playbackModel.item, audioStream);
                      final newModel = await playbackModel.setAudio(audioStream, player);
                      ref.read(playBackModel.notifier).update((state) => newModel);
                      if (newModel != null) {
                        await ref.read(playbackModelHelper).shouldReload(newModel);
                      }
                    });
              },
            ).toList(),
          );
        },
      );
    },
  );
}

const double minPlaybackRate = 0.25;
const double maxPlaybackRate = 3.0;
const double playbackRateStep = 0.05;
const List<double> playbackRatePresets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

String _rateLabel(double value) => "x${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}";

Future<void> showPlaybackSpeed(BuildContext context) {
  return showDialog(
    context: context,
    builder: (context) {
      return Consumer(
        builder: (context, ref, child) {
          final player = ref.watch(videoPlayerProvider);
          final lastSpeed = ref.watch(playbackRateProvider);

          void setSpeed(double value) {
            final rate = (value.clamp(minPlaybackRate, maxPlaybackRate) * 100).round() / 100;
            ref.read(playbackRateProvider.notifier).state = rate;
            player.setSpeed(rate);
          }

          return SimpleDialog(
            contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
            title: Row(children: [Text(context.localized.playbackRate)]),
            children: [
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12).copyWith(top: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: lastSpeed > minPlaybackRate ? () => setSpeed(lastSpeed - playbackRateStep) : null,
                      icon: const Icon(IconsaxPlusLinear.minus),
                    ),
                    Flexible(
                      child: SizedBox(
                        width: 300,
                        child: FladderSlider(
                          min: minPlaybackRate,
                          max: maxPlaybackRate,
                          value: lastSpeed,
                          divisions: 55,
                          onChanged: setSpeed,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: lastSpeed < maxPlaybackRate ? () => setSpeed(lastSpeed + playbackRateStep) : null,
                      icon: const Icon(IconsaxPlusLinear.add),
                    ),
                    if (AdaptiveLayout.of(context).isDesktop)
                      _PlaybackRateField(value: lastSpeed, onSubmitted: setSpeed)
                    else
                      Text("x${lastSpeed.toStringAsFixed(2)}"),
                  ].addInBetween(const SizedBox(width: 8)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(top: 12),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: playbackRatePresets
                      .map(
                        (preset) => ChoiceChip(
                          label: Text(_rateLabel(preset)),
                          labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                          visualDensity: VisualDensity.compact,
                          showCheckmark: false,
                          selected: (lastSpeed - preset).abs() < 0.001,
                          onSelected: (_) => setSpeed(preset),
                        ),
                      )
                      .toList(),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

class _PlaybackRateField extends StatefulWidget {
  final double value;
  final ValueChanged<double> onSubmitted;

  const _PlaybackRateField({required this.value, required this.onSubmitted});

  @override
  State<_PlaybackRateField> createState() => _PlaybackRateFieldState();
}

class _PlaybackRateFieldState extends State<_PlaybackRateField> {
  late final TextEditingController _controller = TextEditingController(text: widget.value.toStringAsFixed(2));
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(covariant _PlaybackRateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !_focusNode.hasFocus) {
      _controller.text = widget.value.toStringAsFixed(2);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit(String text) {
    final parsed = double.tryParse(text.replaceAll(',', '.'));
    final rate = (parsed ?? widget.value).clamp(minPlaybackRate, maxPlaybackRate);
    _controller.text = rate.toStringAsFixed(2);
    _focusNode.unfocus();
    widget.onSubmitted(rate);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 84,
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: const InputDecoration(
          isDense: true,
          prefixText: "x",
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        ),
        onSubmitted: _submit,
        onTapOutside: (_) => _submit(_controller.text),
      ),
    );
  }
}

Future<void> showOrientationOptions(BuildContext context, WidgetRef ref) async {
  Set<DeviceOrientation> orientations = ref
      .read(videoPlayerSettingsProvider
          .select((value) => value.allowedOrientations ?? Set.from(DeviceOrientation.values)))
      .toSet();

  void toggleOrientation(DeviceOrientation orientation) {
    if (orientations.contains(orientation) && orientations.length > 1) {
      orientations.remove(orientation);
    } else {
      orientations.add(orientation);
    }
  }

  await showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(builder: (context, state) {
        return SimpleDialog(
          contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
          title: Row(children: [Text(context.localized.playerSettingsOrientationTitle)]),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12).copyWith(top: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Divider(),
                  ...DeviceOrientation.values.map(
                    (orientation) => CheckboxListTile(
                      title: Text(orientation.label(context)),
                      value: orientations.contains(orientation),
                      onChanged: (value) {
                        state(() => toggleOrientation(orientation));
                      },
                    ),
                  ),
                  const Divider(),
                  Row(
                    mainAxisSize: MainAxisSize.max,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(context.localized.cancel),
                      ),
                      FilledButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          ref.read(videoPlayerSettingsProvider.notifier).toggleOrientation(orientations);
                        },
                        child: Text(context.localized.save),
                      ),
                    ].addInBetween(const SizedBox(width: 8)),
                  )
                ].addInBetween(const SizedBox(width: 8)),
              ),
            )
          ],
        );
      });
    },
  );
}
