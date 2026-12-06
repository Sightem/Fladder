import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/providers/connectivity_provider.dart' show offlineStateProvider;
import 'package:fladder/providers/items/series_details_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/details_screens/components/media_stream_information.dart';
import 'package:fladder/screens/details_screens/components/overview_header.dart';
import 'package:fladder/screens/details_screens/components/theme_song_scope.dart';
import 'package:fladder/screens/details_screens/mobile_detail_view.dart';
import 'package:fladder/screens/seerr/widgets/seerr_poster_row.dart';
import 'package:fladder/screens/seerr/widgets/seerr_report_issue_dialog.dart';
import 'package:fladder/screens/shared/detail_scaffold.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/screens/shared/media/components/media_play_button.dart';
import 'package:fladder/screens/shared/media/episode_posters.dart';
import 'package:fladder/screens/shared/media/expanding_text.dart';
import 'package:fladder/screens/shared/media/external_urls.dart';
import 'package:fladder/screens/shared/media/people_row.dart';
import 'package:fladder/screens/shared/media/person_list_.dart';
import 'package:fladder/screens/shared/media/poster_row.dart';
import 'package:fladder/screens/shared/media/season_row.dart';
import 'package:fladder/screens/shared/media/special_features_row.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:fladder/util/item_base_model/play_item_helpers.dart';
import 'package:fladder/util/list_padding.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/people_extension.dart';
import 'package:fladder/util/router_extension.dart';
import 'package:fladder/util/seerr_helpers.dart';
import 'package:fladder/util/smart_sync_helper.dart';
import 'package:fladder/util/widget_extensions.dart';
import 'package:fladder/widgets/shared/ensure_visible.dart';
import 'package:fladder/widgets/shared/item_actions.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';
import 'package:fladder/widgets/shared/pull_to_refresh.dart';
import 'package:fladder/widgets/shared/selectable_icon_button.dart';

class SeriesDetailScreen extends ConsumerStatefulWidget {
  final ItemBaseModel item;
  const SeriesDetailScreen({required this.item, super.key});

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends ConsumerState<SeriesDetailScreen> {
  StateNotifierProvider<SeriesDetailViewNotifier, SeriesModel?> get providerId =>
      seriesDetailsProvider(widget.item.id);
  bool _fetchFailed = false;

  Future<void> _fetchForPhone() async {
    if (!mounted) return;
    if (_fetchFailed) {
      setState(() => _fetchFailed = false);
    }
    await ref.read(providerId.notifier).fetchDetails(widget.item);
    if (!mounted) return;
    if (ref.read(providerId) == null) {
      setState(() => _fetchFailed = true);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (AppleHig.isPhoneLayout(context)) {
        _fetchForPhone();
      }
    });
  }

  @override
  void didUpdateWidget(covariant SeriesDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _fetchFailed = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (AppleHig.isPhoneLayout(context)) {
          _fetchForPhone();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final details = ref.watch(providerId);
    final seerrCreds = ref.watch(userProvider.select((u) => u?.seerrCredentials));
    final seerrConfigured = SeerrHelpers.isConfigured(seerrCreds);
    final isOffline = ref.watch(offlineStateProvider);
    final seerrUser = (seerrConfigured && !isOffline) ? ref.watch(seerrUserProvider) : null;
    final canReportIssue = seerrConfigured &&
        !isOffline &&
        details != null &&
        (details.tmdbId != null || details.tvdbId != null) &&
        seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.createIssues) ||
            seerrUser.hasPermission(SeerrPermission.manageIssues));

    List<ItemAction> extraActions(BuildContext actionContext) {
      if (!canReportIssue) return const <ItemAction>[];
      final target = details;
      return <ItemAction>[
        ItemActionButton(
          icon: const Icon(IconsaxPlusLinear.warning_2),
          label: const Text('Report Seerr issue'),
          action: () => showSeerrReportIssueDialog(
            context: actionContext,
            title: target.name,
            mediaType: SeerrMediaType.tvshow,
            tmdbId: target.tmdbId,
            tvdbId: target.tvdbId,
            availableSeasons: target.seasons?.map((s) => s.season).toList(),
          ),
        ),
      ];
    }

    final wrapAlignment =
        AdaptiveLayout.viewSizeOf(context) != ViewSize.phone ? WrapAlignment.start : WrapAlignment.center;

    final currentEpisode = details?.nextUp;

    if (AppleHig.isPhoneLayout(context)) {
      return ThemeSongScope(
        itemId: widget.item.id,
        child: PullToRefresh(
          refreshOnStart: false,
          contextRefresh: true,
          serverUpdateItemId: widget.item.id,
          onRefresh: _fetchForPhone,
          child: (_) => details == null
              ? FladderDarkScope(
                  child: Scaffold(
                    backgroundColor: FladderPalette.canvas,
                    appBar: AppBar(
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      leading: BackButton(
                        color: FladderPalette.textPrimary,
                        onPressed: () => context.router.popBack(),
                      ),
                    ),
                    body: Center(
                      child: _fetchFailed
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 12,
                              children: [
                                Text(
                                  context.localized.somethingWentWrong,
                                  style: AppleHig.metaStyle(size: 14),
                                ),
                                FilledButton(
                                  onPressed: _fetchForPhone,
                                  child: Text(context.localized.retry),
                                ),
                              ],
                            )
                          : const FladderAdaptiveSpinner(radius: 14),
                    ),
                  ),
                )
              : MobileSeriesDetailView(
                  key: ValueKey(details.id),
                  details: details,
                  onRefresh: () => ref.read(providerId.notifier).fetchDetails(widget.item),
                  extraActions: extraActions,
                ),
        ),
      );
    }

    return ThemeSongScope(
      itemId: widget.item.id,
      child: DetailScaffold(
        label: details?.name ?? "",
      item: details,
      actions: (context) {
        if (details == null) return null;
        final downloadNextAction = buildSmartDownloadNextAction(
          context,
          ref,
          episodes: details.availableEpisodes ?? const [],
        );
        return details.generateActions(
          context,
          ref,
          exclude: {
            ItemActions.play,
            ItemActions.playFromStart,
            ItemActions.details,
          },
          otherActions: [
            ?downloadNextAction,
            ...extraActions(context),
          ],
          onDeleteSuccesFully: (item) {
            if (context.mounted) {
              context.router.popBack();
            }
          },
        );
      },
      onRefresh: () => ref.read(providerId.notifier).fetchDetails(widget.item),
      backDrops: details?.images,
      content: (detailsContext, padding) => details != null
          ? [
              OverviewHeader(
                name: details.name,
                image: details.images,
                mainButton: currentEpisode != null
                    ? MediaPlayButton(
                        item: currentEpisode,
                        onPressed: (restart) async {
                          await currentEpisode.play(
                            detailsContext,
                            ref,
                            startPosition: restart ? Duration.zero : null,
                          );
                          if (!mounted) return;
                          ref.read(providerId.notifier).fetchDetails(widget.item);
                        },
                        onLongPressed: (restart) async {
                          await currentEpisode.play(
                            detailsContext,
                            ref,
                            showPlaybackOption: true,
                            startPosition: restart ? Duration.zero : null,
                          );
                          if (!mounted) return;
                          ref.read(providerId.notifier).fetchDetails(widget.item);
                        },
                      )
                    : null,
                centerButtons: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  alignment: wrapAlignment,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SelectableIconButton(
                      onPressed: () async {
                        await ref.read(userProvider.notifier).setAsFavorite(!details.userData.isFavourite, details.id);
                      },
                      selected: details.userData.isFavourite,
                      selectedIcon: IconsaxPlusBold.heart,
                      icon: IconsaxPlusLinear.heart,
                    ),
                    SelectableIconButton(
                      onPressed: () async {
                        await ref.read(userProvider.notifier).markAsPlayed(!details.userData.played, details.id);
                      },
                      selected: details.userData.played,
                      selectedIcon: IconsaxPlusBold.tick_circle,
                      icon: IconsaxPlusLinear.tick_circle,
                    ),
                    if (canReportIssue)
                      Tooltip(
                        message: 'Report Seerr issue',
                        child: SelectableIconButton(
                          refreshOnEnd: false,
                          onPressed: () => showSeerrReportIssueDialog(
                            context: detailsContext,
                            title: details.name,
                            mediaType: SeerrMediaType.tvshow,
                            tmdbId: details.tmdbId,
                            tvdbId: details.tvdbId,
                            availableSeasons: details.seasons?.map((s) => s.season).toList(),
                          ),
                          selected: false,
                          icon: IconsaxPlusLinear.warning_2,
                        ),
                      ),
                    SelectableIconButton(
                      onPressed: () {
                        final downloadNextAction = buildSmartDownloadNextAction(
                          detailsContext,
                          ref,
                          episodes: details.availableEpisodes ?? const [],
                        );
                        showBottomSheetPill(
                          context: detailsContext,
                          item: details,
                          content: (context, scrollController) => ListView(
                            controller: scrollController,
                            shrinkWrap: true,
                            children: details
                                .generateActions(
                                  detailsContext,
                                  ref,
                                  exclude: {
                                    ItemActions.openParent,
                                    ItemActions.details,
                                  },
                                  otherActions: [
                                    ?downloadNextAction,
                                    ...extraActions(detailsContext),
                                  ],
                                  onDeleteSuccesFully: (item) {
                                    if (detailsContext.mounted) {
                                      detailsContext.router.popBack();
                                    }
                                  },
                                )
                                .listTileItems(context, useIcons: true),
                          ),
                        );
                      },
                      selected: false,
                      refreshOnEnd: false,
                      icon: IconsaxPlusLinear.more,
                    ),
                    ?buildSmartDownloadNextButton(
                      detailsContext,
                      ref,
                      episodes: details.availableEpisodes ?? const [],
                    ),
                  ],
                ),
                padding: padding,
                originalTitle: details.originalTitle,
                productionYear: details.overview.yearAired?.toString() ?? details.overview.productionYear?.toString(),
                runTime: details.overview.runTime,
                studios: details.overview.studios,
                officialRating: details.overview.parentalRating,
                genres: details.overview.genreItems,
                onGenreClicked: (genre) {
                  final itemViewId = details.parentId ?? "";
                  LibrarySearchRoute(
                    parentId: [itemViewId],
                    genres: {genre.name: true},
                  ).push(context);
                },
                mediaStreamHelper: currentEpisode?.mediaStreams != null
                    ? MediaStreamHelper(
                        mediaStream: currentEpisode!.mediaStreams,
                        onItemChanged: (changed) {
                          final updateEpisode = currentEpisode.copyWith(
                            mediaStreams: changed,
                          );
                          ref.read(providerId.notifier).updateEpisodeInfo(updateEpisode);
                        },
                      )
                    : null,
                communityRating: details.overview.communityRating,
              ),
              if (details.overview.summary.isNotEmpty)
                Padding(
                  padding: padding,
                  child: Builder(builder: (context) {
                    return ExpandingText(
                      text: details.overview.summary,
                      onFocusChange: (onFocus) {
                        if (onFocus) {
                          context.ensureVisible(alignment: 1);
                        }
                      },
                    );
                  }),
                ),
              if (details.overview.directors.isNotEmpty)
                PersonList(
                  label: detailsContext.localized.director(2),
                  people: details.overview.directors,
                ).padding(padding),
              if (details.overview.writers.isNotEmpty)
                PersonList(
                  label: detailsContext.localized.writer(2),
                  people: details.overview.writers,
                ).padding(padding),
              if (details.availableEpisodes?.isNotEmpty ?? false)
                Builder(builder: (context) {
                  return EpisodePosters(
                    contentPadding: padding,
                    selectedEpisode: currentEpisode,
                    seasons: details.seasons ?? [],
                    titleActionsPosition:
                        AdaptiveLayout.inputDeviceOf(context) == InputDevice.dPad ? null : VerticalDirection.down,
                    label: context.localized.episode(details.availableEpisodes?.length ?? 2),
                    revealAlignment: 0.8,
                    onEpisodeTap: (action, episode) async {
                      action();
                    },
                    playEpisode: (episode) async {
                      await episode.play(
                        context,
                        ref,
                      );
                      if (!mounted) return;
                      ref.read(providerId.notifier).fetchDetails(widget.item);
                    },
                    episodes: details.availableEpisodes ?? [],
                  );
                }),
              if (details.seasons?.isNotEmpty ?? false)
                SeasonsRow(
                  contentPadding: padding,
                  seasons: details.seasons,
                ),
              if (details.overview.people.actors.isNotEmpty)
                PeopleRow(
                  people: details.overview.people.actors,
                  contentPadding: padding,
                  label: detailsContext.localized.actor(2),
                ),
              if (details.overview.people.guestActors.isNotEmpty)
                PeopleRow(
                  people: details.overview.people.guestActors,
                  contentPadding: padding,
                ),
              if (details.overview.people.crew.isNotEmpty)
                PeopleRow(
                  people: details.overview.people.crew,
                  contentPadding: padding,
                  label: detailsContext.localized.crew,
                ),
              if (details.specialFeatures?.isNotEmpty ?? false)
                SpecialFeaturesRow(
                    contentPadding: padding,
                    label: detailsContext.localized.specialFeature(details.specialFeatures?.length ?? 2),
                    specialFeatures: details.specialFeatures ?? []),
              if (details.related.isNotEmpty)
                PosterRow(
                  posters: details.related,
                  contentPadding: padding,
                  label: detailsContext.localized.related,
                ),
              if (details.seerrRecommended.isNotEmpty)
                SeerrPosterRow(
                  posters: details.seerrRecommended,
                  label: "${detailsContext.localized.discover} ${detailsContext.localized.recommended.toLowerCase()}",
                  contentPadding: padding,
                ),
              if (details.seerrRelated.isNotEmpty)
                SeerrPosterRow(
                  posters: details.seerrRelated,
                  label: "${detailsContext.localized.discover} ${detailsContext.localized.related.toLowerCase()}",
                  contentPadding: padding,
                ),
              if (details.overview.externalUrls?.isNotEmpty == true)
                Padding(
                  padding: padding,
                  child: ExternalUrlsRow(
                    urls: details.overview.externalUrls,
                  ),
                )
            ].addPadding(const EdgeInsets.symmetric(vertical: 16))
          : [],
      ),
    );
  }
}
