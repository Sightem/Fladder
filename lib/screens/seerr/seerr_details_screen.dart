import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/seerr/seerr_details_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/screens/details_screens/components/overview_header.dart';
import 'package:fladder/screens/seerr/seerr_media_management.dart';
import 'package:fladder/screens/seerr/widgets/download_status_label.dart';
import 'package:fladder/screens/seerr/widgets/season_download_progress_widget.dart';
import 'package:fladder/screens/seerr/widgets/seerr_issues_sheet.dart';
import 'package:fladder/screens/seerr/widgets/seerr_poster_row.dart';
import 'package:fladder/screens/seerr/widgets/seerr_report_issue_dialog.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_popup.dart';
import 'package:fladder/screens/seerr/widgets/seerr_requests_sheet.dart';
import 'package:fladder/screens/shared/detail_scaffold.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/media/expanding_text.dart';
import 'package:fladder/screens/shared/media/external_urls.dart';
import 'package:fladder/screens/shared/media/people_row.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/focus_provider.dart';
import 'package:fladder/util/list_padding.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/refresh_state.dart';
import 'package:fladder/util/widget_extensions.dart';
import 'package:fladder/widgets/shared/ensure_visible.dart';

@RoutePage()
class SeerrDetailsScreen extends ConsumerStatefulWidget {
  final String mediaType;
  final int tmdbId;
  final SeerrDashboardPosterModel? poster;

  const SeerrDetailsScreen({
    @PathParam('mediaType') required this.mediaType,
    @PathParam('tmdbId') required this.tmdbId,
    this.poster,
    super.key,
  });

  @override
  ConsumerState<SeerrDetailsScreen> createState() => _SeerrDetailsScreenState();
}

class _SeerrDetailsScreenState extends ConsumerState<SeerrDetailsScreen> {
  SeerrMediaType get _resolvedMediaType =>
      SeerrMediaType.tryFromString(widget.mediaType) ?? widget.poster?.type ?? SeerrMediaType.movie;

  @override
  void initState() {
    super.initState();
    if (widget.poster != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(
              seerrDetailsProvider(
                tmdbId: widget.tmdbId,
                mediaType: _resolvedMediaType,
              ).notifier,
            )
            .seedPoster(widget.poster);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = seerrDetailsProvider(
      tmdbId: widget.tmdbId,
      mediaType: _resolvedMediaType,
    );
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);

    final currentPoster = state.poster ?? widget.poster;
    final wrapAlignment =
        AdaptiveLayout.viewSizeOf(context) != ViewSize.phone ? WrapAlignment.start : WrapAlignment.center;

    final radius = BorderRadius.circular(16);
    final theme = Theme.of(context);

    final itemBaseModel = currentPoster?.itemBaseModel;

    final externalUrls = state.buildExternalUrls();
    final officialTrailerUrl = state.officialTrailerUrl;

    final hasKnownStatus = currentPoster?.hasDisplayStatus ?? false;
    final requests = state.poster?.mediaInfo?.requests ?? [];
    final pendingRequests = requests.where((request) => request.requestStatus == SeerrRequestStatus.pending).toList();

    final rottenTomatoes = state.ratings?.rt;

    final canManageRequest = state.currentUser?.canManageRequests ?? false;
    final hasUsersRequests = requests.any((request) => request.requestedBy?.id == state.currentUser?.id);
    final hasVisibleRequests = (canManageRequest || hasUsersRequests) && requests.isNotEmpty;
    final seerrMediaId = currentPoster?.mediaInfo?.id;
    final canCreateIssues = (state.currentUser?.hasPermission(SeerrPermission.createIssues) ?? false) ||
        (state.currentUser?.hasPermission(SeerrPermission.manageIssues) ?? false);
    final canViewIssues = canCreateIssues || (state.currentUser?.hasPermission(SeerrPermission.viewIssues) ?? false);
    final canReportIssue = seerrMediaId != null && canCreateIssues;
    final canBrowseItemIssues = seerrMediaId != null && canViewIssues;
    final summaryState = ref.watch(seerrDashboardSummaryProvider);
    final isInWatchlist = currentPoster != null &&
        summaryState.watchlist.any(
          (SeerrDashboardPosterModel item) => item.tmdbId == currentPoster.tmdbId && item.type == currentPoster.type,
        );
    final canUseWatchlist =
        currentPoster != null && (state.currentUser?.hasPermission(SeerrPermission.watchlistView) ?? true);
    final hasCenterButtons = hasVisibleRequests ||
        state.hasTrailerAction ||
        canReportIssue ||
        canBrowseItemIssues ||
        canUseWatchlist ||
        (canManageRequest && currentPoster?.mediaInfo != null);

    final canRequestMovie4k = state.currentUser?.canRequest4k(isTv: false) ?? false;
    final hasRequestPermission = state.hasRequestPermission ?? true;
    final hasActiveStandardMovieRequest = requests.any(
          (SeerrMediaRequest r) =>
              !(r.is4k ?? false) &&
              r.requestStatus != SeerrRequestStatus.declined &&
              r.requestStatus != SeerrRequestStatus.failed,
        ) ||
        (currentPoster?.mediaStatus == SeerrMediaStatus.available ||
            currentPoster?.mediaStatus == SeerrMediaStatus.processing ||
            currentPoster?.mediaStatus == SeerrMediaStatus.pending ||
            currentPoster?.mediaStatus == SeerrMediaStatus.partiallyAvailable);
    final hasActive4kMovieRequest = requests.any(
      (SeerrMediaRequest r) =>
          (r.is4k ?? false) &&
          r.requestStatus != SeerrRequestStatus.declined &&
          r.requestStatus != SeerrRequestStatus.failed,
    );

    final hasAnyTvActivity = currentPoster?.type == SeerrMediaType.tvshow &&
        (requests.isNotEmpty ||
            state.seasonStatuses.values.any((s) => s.isKnown && s != SeerrMediaStatus.deleted) ||
            hasKnownStatus);
    final hasUnrequestedTvSeason = currentPoster?.type == SeerrMediaType.tvshow &&
        ((currentPoster?.seasons?.isEmpty ?? true) ||
            currentPoster!.seasons!.any(
              (s) => s.seasonNumber != null && s.seasonNumber! > 0 && !state.isRequestedAlready(s.seasonNumber!),
            ));
    final canRequestTv4k = state.currentUser?.canRequest4k(isTv: true) ?? false;

    final canRequestMore = hasRequestPermission &&
        switch (currentPoster?.type) {
          SeerrMediaType.movie =>
            (!hasActiveStandardMovieRequest && (state.currentUser?.canRequestStandard(isTv: false) ?? true)) ||
                (canRequestMovie4k && !hasActive4kMovieRequest),
          SeerrMediaType.tvshow => hasUnrequestedTvSeason || canRequestTv4k,
          _ => !hasKnownStatus,
        };

    final mainButtonLabel = switch (currentPoster?.type) {
      SeerrMediaType.movie => (hasActiveStandardMovieRequest && canRequestMovie4k && !hasActive4kMovieRequest)
          ? 'Request 4K'
          : context.localized.request,
      SeerrMediaType.tvshow => hasAnyTvActivity ? context.localized.requestMore : context.localized.request,
      _ => context.localized.request,
    };

    return DetailScaffold(
      label: currentPoster?.title ?? context.localized.request,
      backDrops: currentPoster?.images,
      onRefresh: notifier.fetch,
      posterFillsContent: true,
      content: (context, padding) => currentPoster == null
          ? []
          : [
              SizedBox(
                height: MediaQuery.paddingOf(context).top + 16 + 64,
              ),
              OverviewHeader(
                minHeight: 50,
                name: currentPoster.title,
                logoAlignment: Alignment.center,
                poster: currentPoster.images.primary != null
                    ? SizedBox(
                        width: 175,
                        child: Column(
                          mainAxisSize: MainAxisSize.max,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 6,
                          children: [
                            if (hasKnownStatus) const SizedBox(height: 16),
                            SizedBox(
                              width: 175,
                              child: AspectRatio(
                                aspectRatio: 2 / 3,
                                child: FocusButton(
                                  onTap: itemBaseModel != null ? () => itemBaseModel.navigateTo(context) : null,
                                  onFocusChanged: (focus) {
                                    if (focus) {
                                      context.ensureVisible();
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: FladderTheme.defaultPosterDecoration.borderRadius,
                                    ),
                                    foregroundDecoration: FladderTheme.defaultPosterDecoration,
                                    clipBehavior: Clip.hardEdge,
                                    child: FladderImage(
                                      image: currentPoster.images.primary,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (hasKnownStatus) DownloadStatusLabel(poster: currentPoster)
                          ],
                        ),
                      )
                    : null,
                image: currentPoster.images,
                padding: padding,
                productionYear: currentPoster.releaseYear,
                officialRating: state.contentRating,
                communityRating: state.voteAverage,
                additionalLabels: [
                  if (rottenTomatoes != null)
                    if (rottenTomatoes.criticsScore != null) ...[
                      SimpleLabel(
                        label: Text("${rottenTomatoes.criticsScore}%"),
                        iconWidget: SvgPicture.asset(
                          'icons/tomato.svg',
                          width: 16,
                          height: 16,
                          colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                        ),
                        iconColor: Colors.white,
                        color: Colors.redAccent.shade700,
                      ),
                      if (rottenTomatoes.audienceScore != null)
                        SimpleLabel(
                          label: Text("${rottenTomatoes.audienceScore}%"),
                          iconWidget: SvgPicture.asset(
                            'icons/popcorn_bucket.svg',
                            width: 16,
                            height: 16,
                            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                          ),
                          iconColor: Colors.white,
                          color: Colors.orange.shade700,
                        ),
                    ],
                ],
                genres: state.genres.map((e) => GenreItems(id: e.id?.toString() ?? "", name: e.name ?? "")).toList(),
                mainButton: Builder(
                  builder: (context) {
                    return FocusButton(
                      autoFocus: AdaptiveLayout.inputDeviceOf(context) == InputDevice.dPad,
                      onTap: canRequestMore
                          ? () async {
                              await openSeerrRequestPopup(context, currentPoster);
                              if (!mounted) return;
                              await notifier.fetch();
                              if (!mounted) return;
                              await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                            }
                          : null,
                      borderRadius: radius,
                      onFocusChanged: (value) {
                        if (value) {
                          context.ensureVisible(
                            alignment: 1.0,
                          );
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer.withAlpha(canRequestMore ? 255 : 100),
                          borderRadius: radius,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10.0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  mainButtonLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onPrimaryContainer.withAlpha(canRequestMore ? 255 : 100),
                                  ),
                                ),
                              ),
                              Icon(
                                IconsaxPlusLinear.add,
                                color: theme.colorScheme.onPrimaryContainer.withAlpha(canRequestMore ? 255 : 100),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                centerButtons: hasCenterButtons
                    ? Builder(
                        builder: (context) {
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: wrapAlignment,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (hasVisibleRequests)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    final extendedApi = ref.read(seerrExtendedApiProvider);
                                    await showSeerrRequestsSheet(
                                      context: context,
                                      poster: currentPoster,
                                      requests: requests,
                                      onApprove: (int requestId) async {
                                        await extendedApi.approveRequest(requestId);
                                        if (!mounted) return;
                                        await notifier.fetch();
                                        if (!mounted) return;
                                        await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                                      },
                                      onDecline: (int requestId) async {
                                        await extendedApi.declineRequest(requestId);
                                        if (!mounted) return;
                                        await notifier.fetch();
                                        if (!mounted) return;
                                        await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                                      },
                                      onRetry: (int requestId) async {
                                        await extendedApi.retryRequest(requestId);
                                        if (!mounted) return;
                                        await notifier.fetch();
                                        if (!mounted) return;
                                        await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                                      },
                                      onDelete: (int requestId) async {
                                        await extendedApi.deleteRequest(requestId);
                                        if (!mounted) return;
                                        await notifier.fetch();
                                        if (!mounted) return;
                                        await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                                      },
                                    );
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.tertiaryContainer,
                                      borderRadius: radius,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 8,
                                        children: [
                                          Text(
                                            pendingRequests.isNotEmpty
                                                ? context.localized.pendingRequests(pendingRequests.length)
                                                : '${context.localized.manageRequest} (${requests.length})',
                                            style: theme.textTheme.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: theme.colorScheme.onTertiaryContainer,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (state.hasTrailerAction)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    if (officialTrailerUrl == null) return;
                                    await launchUrl(context, officialTrailerUrl);
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.tertiaryContainer,
                                      borderRadius: radius,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 8,
                                        children: [
                                          Text(
                                            context.localized.viewTrailer,
                                            style: theme.textTheme.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: theme.colorScheme.onTertiaryContainer,
                                            ),
                                          ),
                                          Icon(
                                            IconsaxPlusLinear.video_play,
                                            color: theme.colorScheme.onTertiaryContainer,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (canReportIssue)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    final seasonNumbers = (currentPoster.seasons ?? const <SeerrSeason>[])
                                        .map((SeerrSeason s) => s.seasonNumber)
                                        .whereType<int>()
                                        .toList();
                                    final reported = await showSeerrReportIssueDialog(
                                      context: context,
                                      title: currentPoster.title,
                                      mediaType: currentPoster.type,
                                      tmdbId: currentPoster.tmdbId,
                                      seerrMediaId: seerrMediaId,
                                      availableSeasons: seasonNumbers,
                                    );
                                    if (reported && mounted) {
                                      await notifier.fetch();
                                      if (!mounted) return;
                                      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                                    }
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.tertiaryContainer,
                                      borderRadius: radius,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        spacing: 8,
                                        children: [
                                          Icon(
                                            IconsaxPlusLinear.warning_2,
                                            color: theme.colorScheme.onTertiaryContainer,
                                          ),
                                          Text(
                                            'Report Issue',
                                            style: theme.textTheme.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: theme.colorScheme.onTertiaryContainer,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (canBrowseItemIssues)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    await showSeerrIssuesSheet(
                                      context: context,
                                      filterMediaId: seerrMediaId,
                                      filterTmdbId: currentPoster.tmdbId,
                                      filterMediaType: currentPoster.type,
                                      filterTitle: currentPoster.title,
                                    );
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Tooltip(
                                    message: 'View issues',
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.tertiaryContainer,
                                        borderRadius: radius,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(10.0),
                                        child: Icon(
                                          IconsaxPlusLinear.danger,
                                          color: theme.colorScheme.onTertiaryContainer,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (canUseWatchlist)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    try {
                                      final added = await ref
                                          .read(seerrDashboardSummaryProvider.notifier)
                                          .toggleWatchlist(currentPoster);
                                      if (!context.mounted) return;
                                      FladderSnack.show(
                                        added ? 'Added to Seerr watchlist' : 'Removed from Seerr watchlist',
                                        context: context,
                                      );
                                    } catch (e) {
                                      if (!context.mounted) return;
                                      FladderSnack.show('Watchlist unavailable: $e', context: context);
                                    }
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Tooltip(
                                    message: isInWatchlist ? 'Remove from watchlist' : 'Add to watchlist',
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: isInWatchlist
                                            ? theme.colorScheme.primaryContainer
                                            : theme.colorScheme.tertiaryContainer,
                                        borderRadius: radius,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(10.0),
                                        child: Icon(
                                          isInWatchlist ? IconsaxPlusBold.bookmark : IconsaxPlusLinear.bookmark,
                                          color: isInWatchlist
                                              ? theme.colorScheme.onPrimaryContainer
                                              : theme.colorScheme.onTertiaryContainer,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if ((hasVisibleRequests || canManageRequest) && currentPoster.mediaInfo != null)
                                FocusButton(
                                  autoFocus: false,
                                  onTap: () async {
                                    await showMediaManagementSheet(
                                      context: context,
                                      mediaInfo: currentPoster,
                                      onActionComplete: () => context.refreshData(),
                                    );
                                  },
                                  borderRadius: radius,
                                  onFocusChanged: (value) {
                                    if (value) {
                                      context.ensureVisible(
                                        alignment: 1.0,
                                      );
                                    }
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.tertiaryContainer,
                                      borderRadius: radius,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10.0),
                                      child: Icon(
                                        IconsaxPlusLinear.setting_4,
                                        color: theme.colorScheme.onTertiaryContainer,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      )
                    : null,
              ),
              ExpandingText(
                text: currentPoster.overview.trim().isEmpty
                    ? context.localized.noOverviewAvailable
                    : currentPoster.overview,
              ).padding(padding),
              if (currentPoster.type == SeerrMediaType.tvshow && (currentPoster.seasons?.isNotEmpty ?? false))
                _SeerrSeasonsSection(
                  state: state,
                  notifier: notifier,
                  onToggle: (seasonNumber, enabled) {},
                  seasons: currentPoster.seasons ?? const [],
                  seasonStatuses: state.seasonStatuses,
                ).padding(padding),
              if (state.people.isNotEmpty)
                PeopleRow(
                  people: state.people,
                  contentPadding: padding,
                  onTap: () {},
                ),
              if (state.recommended.isNotEmpty)
                SeerrPosterRow(
                  posters: state.recommended,
                  label: "${context.localized.discover} ${context.localized.recommended.toLowerCase()}",
                  contentPadding: padding,
                ),
              if (state.similar.isNotEmpty)
                SeerrPosterRow(
                  posters: state.similar,
                  label: "${context.localized.discover} ${context.localized.related.toLowerCase()}",
                  contentPadding: padding,
                ),
              if (externalUrls.isNotEmpty)
                ExternalUrlsRow(
                  urls: externalUrls,
                ).padding(padding),
            ].addPadding(const EdgeInsets.symmetric(vertical: 16)),
    );
  }
}

class _SeerrSeasonsSection extends StatelessWidget {
  final SeerrDetailsModel state;
  final SeerrDetails notifier;
  final List<SeerrSeason> seasons;
  final Map<int, SeerrMediaStatus> seasonStatuses;
  final void Function(int seasonNumber, bool enabled) onToggle;

  const _SeerrSeasonsSection({
    required this.state,
    required this.notifier,
    required this.seasons,
    required this.seasonStatuses,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(
          context.localized.season(seasons.length),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        ...seasons.map((season) {
          final seasonNumber = season.seasonNumber;
          if (seasonNumber == null) return const SizedBox.shrink();
          final status = seasonStatuses[seasonNumber];
          final isExpanded = state.expandedSeasons[seasonNumber] ?? false;
          final episodes = state.episodesCache[seasonNumber] ?? [];

          return _SeasonCard(
            season: season,
            seasonNumber: seasonNumber,
            status: status,
            isExpanded: isExpanded,
            episodes: episodes,
            onToggle: () => notifier.toggleSeasonExpanded(seasonNumber),
            poster: state.poster,
          );
        }),
      ],
    );
  }
}

class _SeasonCard extends StatelessWidget {
  final SeerrSeason season;
  final int seasonNumber;
  final SeerrMediaStatus? status;
  final bool isExpanded;
  final List<SeerrEpisode> episodes;
  final VoidCallback onToggle;
  final SeerrDashboardPosterModel? poster;

  const _SeasonCard({
    required this.season,
    required this.seasonNumber,
    required this.status,
    required this.isExpanded,
    required this.episodes,
    required this.onToggle,
    this.poster,
  });

  @override
  Widget build(BuildContext context) {
    final standardDownloads =
        poster?.mediaInfo?.downloadStatus?.where((d) => d.episode?.seasonNumber == seasonNumber).toList() ?? [];
    final fourKDownloads =
        poster?.mediaInfo?.downloadStatus4k?.where((d) => d.episode?.seasonNumber == seasonNumber).toList() ?? [];
    final seasonDownloads = <SeerrDownloadStatus>[...standardDownloads, ...fourKDownloads];

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: FladderTheme.smallShape.borderRadius,
      ),
      child: Column(
        children: [
          FocusButton(
            onTap: onToggle,
            onFocusChanged: (focus) {
              if (focus) {
                context.ensureVisible();
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (status != null && status != SeerrMediaStatus.unknown)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: status!.color.withAlpha(200),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                status!.label(context),
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ),
                        Text(
                          "${context.localized.season(1)} $seasonNumber",
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        if (season.episodeCount != null)
                          Text(
                            '${season.episodeCount} ${context.localized.episode(season.episodeCount ?? 0)}',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                                ),
                          ),
                        if (seasonDownloads.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          SeasonDownloadProgressWidget(downloads: seasonDownloads),
                        ],
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      IconsaxPlusLinear.arrow_down,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            child: isExpanded
                ? Column(
                    children: episodes.map((episode) {
                      return _EpisodeCard(episode: episode);
                    }).toList(),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  final SeerrEpisode episode;

  const _EpisodeCard({required this.episode});

  @override
  Widget build(BuildContext context) {
    final posterUrl = episode.stillUrl;
    final posterImage = posterUrl == null
        ? null
        : ImageData(path: posterUrl, key: 'seerr_episode_${episode.id ?? episode.episodeNumber}');

    return FocusButton(
      onTap: AdaptiveLayout.inputDeviceOf(context) == InputDevice.dPad ? () {} : null,
      onFocusChanged: (focus) {
        if (focus) {
          context.ensureVisible();
        }
      },
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: Theme.of(context).colorScheme.surfaceContainer,
              width: 1,
            ),
          ),
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'E${episode.episodeNumber}',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.onPrimaryContainer,
                              ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          episode.name ?? 'Episode ${episode.episodeNumber}',
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  if (episode.overview != null && episode.overview!.isNotEmpty)
                    Text(
                      episode.overview!,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                          ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (episode.airDate != null && episode.airDate!.isNotEmpty)
                    Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text(
                        episode.airDate!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                ],
              ),
            ),
            if (posterImage != null)
              Container(
                decoration: BoxDecoration(
                  borderRadius: FladderTheme.defaultPosterDecoration.borderRadius,
                ),
                foregroundDecoration: FladderTheme.defaultPosterDecoration,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: 175,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: FladderImage(
                      image: posterImage,
                      fit: BoxFit.cover,
                      placeHolder: Container(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        child: Center(
                          child: Icon(
                            IconsaxPlusLinear.video,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            size: 32,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
