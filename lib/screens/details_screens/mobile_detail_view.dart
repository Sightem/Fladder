import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/connectivity_provider.dart' show offlineStateProvider;
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/sync/sync_provider_helpers.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/details_screens/components/seasons_seerr_sheet.dart';
import 'package:fladder/screens/seerr/widgets/seerr_report_issue_dialog.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_popup.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/media/expanding_text.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:fladder/util/item_base_model/play_item_helpers.dart';
import 'package:fladder/util/router_extension.dart';
import 'package:fladder/util/seerr_helpers.dart';
import 'package:fladder/widgets/shared/item_actions.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';

typedef _SeerrLookupKey = ({int tmdbId, SeerrMediaType mediaType});

/// Companion provider fetching Seerr poster/season status for any Jellyfin item with a TMDB ID.
final itemSeerrPosterProvider =
    FutureProvider.autoDispose.family<SeerrDashboardPosterModel?, _SeerrLookupKey>((ref, key) async {
  final creds = ref.watch(userProvider.select((u) => u?.seerrCredentials));
  final isOffline = ref.watch(offlineStateProvider);
  if (!SeerrHelpers.isConfigured(creds) || isOffline) return null;

  try {
    final seerrApi = ref.read(seerrApiProvider);
    final poster = await seerrApi.fetchDashboardPosterFromIds(
      tmdbId: key.tmdbId,
      mediaType: key.mediaType,
    );
    if (poster == null) return null;
    if (key.mediaType == SeerrMediaType.tvshow) {
      final tvResp = await seerrApi.tvDetails(tvId: key.tmdbId);
      if (tvResp.isSuccessful && tvResp.body != null) {
        final tv = tvResp.body!;
        final statuses = SeerrHelpers.buildSeasonStatusMap(tv);
        return poster.copyWith(
          seasons: tv.seasons,
          seasonStatuses: statuses.isEmpty ? poster.seasonStatuses : statuses,
          mediaInfo: tv.mediaInfo ?? poster.mediaInfo,
        );
      }
    }
    return poster;
  } catch (_) {
    return null;
  }
});

enum _SeriesDetailTab { episodes, moreLikeThis, details }

enum _MovieDetailTab { moreLikeThis, chapters, details }

/// Unified Netflix-faithful + Apple HIG Series detail screen for mobile (`03 · Show Detail`).
class MobileSeriesDetailView extends ConsumerStatefulWidget {
  final SeriesModel details;
  final Future<void> Function() onRefresh;
  final List<ItemAction> Function(BuildContext context) extraActions;

  const MobileSeriesDetailView({
    required this.details,
    required this.onRefresh,
    required this.extraActions,
    super.key,
  });

  @override
  ConsumerState<MobileSeriesDetailView> createState() => _MobileSeriesDetailViewState();
}

class _MobileSeriesDetailViewState extends ConsumerState<MobileSeriesDetailView> {
  _SeriesDetailTab _activeTab = _SeriesDetailTab.episodes;
  int? _selectedSeason;

  @override
  void initState() {
    super.initState();
    _selectedSeason = widget.details.nextUp?.season ?? widget.details.seasons?.firstOrNull?.season;
  }

  @override
  void didUpdateWidget(covariant MobileSeriesDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.details.id != widget.details.id) {
      _activeTab = _SeriesDetailTab.episodes;
      _selectedSeason = widget.details.nextUp?.season ?? widget.details.seasons?.firstOrNull?.season;
    } else {
      _selectedSeason ??= widget.details.nextUp?.season ?? widget.details.seasons?.firstOrNull?.season;
    }
  }

  String _formatRuntime(Duration? d) {
    if (d == null || d.inMinutes <= 0) return '';
    final hrs = d.inHours;
    final mins = d.inMinutes % 60;
    return hrs > 0 ? '${hrs}h ${mins}m' : '${mins}m';
  }

  String _missingSeasonRangeLabel(List<int> missing) {
    if (missing.isEmpty) return '';
    if (missing.length == 1) return '+ Request Season ${missing.first}';
    final isContiguous = missing.last - missing.first == missing.length - 1;
    if (isContiguous) return '+ Request Seasons ${missing.first}–${missing.last}';
    return '+ Request ${missing.length} Seasons';
  }

  String? _seerrAvailabilitySummary(SeriesModel details, SeerrDashboardPosterModel? seerrPoster) {
    if (seerrPoster == null) return null;
    final seerrSeasons = (seerrPoster.seasons ?? const <SeerrSeason>[]).where((s) => (s.seasonNumber ?? 0) > 0).toList();
    if (seerrSeasons.isEmpty) return null;

    final libCount = (details.seasons ?? const []).where((s) => s.season > 0).length;
    final totalCount = seerrSeasons.length;
    if (libCount >= totalCount && totalCount > 0) return null;

    final parts = <String>['$libCount of $totalCount Seasons in Library'];

    final downloads = [
      ...?seerrPoster.mediaInfo?.downloadStatus,
      ...?seerrPoster.mediaInfo?.downloadStatus4k,
    ];
    if (downloads.isNotEmpty) {
      final firstSeason = downloads.first.episode?.seasonNumber;
      double total = 0;
      double left = 0;
      for (final d in downloads) {
        if (firstSeason != null && d.episode?.seasonNumber != firstSeason) continue;
        final sz = d.size ?? 0;
        if (sz > 0) {
          total += sz;
          left += (d.sizeLeft ?? 0).clamp(0, sz);
        }
      }
      if (total > 0 && firstSeason != null) {
        final pct = (((total - left) / total) * 100).round().clamp(0, 100);
        parts.add('Season $firstSeason Downloading ($pct%)');
      }
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    final currentEpisode = details.nextUp ?? details.availableEpisodes?.firstOrNull;
    final seerrCreds = ref.watch(userProvider.select((u) => u?.seerrCredentials));
    final seerrConfigured = SeerrHelpers.isConfigured(seerrCreds);
    final isOffline = ref.watch(offlineStateProvider);
    final canDownload = ref.watch(showSyncButtonProviderProvider) && !kIsWeb && !isOffline;
    final seerrUser = (seerrConfigured && !isOffline) ? ref.watch(seerrUserProvider) : null;

    final seerrKey = details.tmdbId != null ? (tmdbId: details.tmdbId!, mediaType: SeerrMediaType.tvshow) : null;
    final seerrPosterAsync = seerrKey != null ? ref.watch(itemSeerrPosterProvider(seerrKey)) : null;
    final seerrPoster = seerrPosterAsync?.asData?.value;
    final hasSeerrWatchlist = seerrConfigured && !isOffline && seerrPoster != null;
    final inSeerrWatchlist = hasSeerrWatchlist &&
        ref.watch(
          seerrDashboardSummaryProvider.select(
            (s) => s.watchlist.any((w) => w.tmdbId == seerrPoster.tmdbId && w.type == seerrPoster.type),
          ),
        );

    final canReportIssue = seerrConfigured &&
        !isOffline &&
        (details.tmdbId != null || details.tvdbId != null) &&
        seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.createIssues) ||
            seerrUser.hasPermission(SeerrPermission.manageIssues));

    final libSeasonNumbers = (details.seasons ?? const []).map((s) => s.season).where((n) => n > 0).toSet();
    final seerrSeasonNumbers = (seerrPoster?.seasons ?? const <SeerrSeason>[])
        .map((s) => s.seasonNumber)
        .whereType<int>()
        .where((n) => n > 0)
        .toList()
      ..sort();
    final seerrStatuses = seerrPoster?.seasonStatuses ?? const <int, SeerrMediaStatus>{};
    final missingSeasons = seerrSeasonNumbers.where((n) {
      if (libSeasonNumbers.contains(n)) return false;
      final status = seerrStatuses[n];
      return status == null || !status.isKnown || status == SeerrMediaStatus.deleted;
    }).toList();

    final availabilitySummary = _seerrAvailabilitySummary(details, seerrPoster);
    final regularSeasons = (details.seasons ?? const []).where((s) => s.season > 0).toList()
      ..sort((a, b) => a.season.compareTo(b.season));
    final allLibrarySeasons = details.seasons ?? const [];
    final activeSeason = _selectedSeason ?? regularSeasons.firstOrNull?.season ?? allLibrarySeasons.firstOrNull?.season;
    final seasonEpisodes = activeSeason == null
        ? const <EpisodeModel>[]
        : ((details.availableEpisodes ?? const <EpisodeModel>[])
            .where((e) => e.season == activeSeason)
            .toList()
          ..sort((a, b) => a.episode.compareTo(b.episode)));

    final currentEpSynced = currentEpisode != null ? ref.watch(syncedItemProvider(currentEpisode)).value : null;
    final canDownloadCurrentEpisode =
        currentEpisode != null && (currentEpSynced != null || (canDownload && currentEpisode.canDownload == true));

    final playCtaLabel = currentEpisode != null
        ? (currentEpisode.progress > 0
            ? 'Resume S${currentEpisode.season}:E${currentEpisode.episode}'
            : 'Play S${currentEpisode.season}:E${currentEpisode.episode}')
        : 'Play';

    final downloadCtaLabel = currentEpisode != null
        ? (currentEpSynced != null
            ? 'Downloaded S${currentEpisode.season}:E${currentEpisode.episode}'
            : 'Download S${currentEpisode.season}:E${currentEpisode.episode}')
        : 'Download';

    final ImageData? heroBackdrop =
        details.images?.backDrop?.firstOrNull ?? details.bannerImage ?? details.getPosters?.primary;
    final mediaPadding = MediaQuery.paddingOf(context);
    final bottomInset = mediaPadding.bottom;
    final hLeft = 16 + mediaPadding.left;
    final hRight = 16 + mediaPadding.right;

    void openMoreSheet() {
      showBottomSheetPill(
        context: context,
        item: details,
        content: (sheetContext, scrollController) => ListView(
          controller: scrollController,
          shrinkWrap: true,
          children: details
              .generateActions(
                context,
                ref,
                exclude: {ItemActions.openParent, ItemActions.details},
                otherActions: widget.extraActions(context),
                onDeleteSuccesFully: (_) {
                  if (context.mounted) {
                    context.router.popBack();
                  }
                },
              )
              .listTileItems(sheetContext, useIcons: true),
        ),
      );
    }

    Future<void> openSeasonsSheet() async {
      final picked = await showSeasonsSeerrSheet(
        context: context,
        seriesTitle: details.name,
        librarySeasons: details.seasons ?? const [],
        activeSeasonNumber: activeSeason,
        seerrPoster: seerrPoster,
        onSeerrMutated: () {
          if (!mounted) return;
          if (seerrKey != null) ref.invalidate(itemSeerrPosterProvider(seerrKey));
          widget.onRefresh();
        },
      );
      if (picked != null && mounted) {
        setState(() => _selectedSeason = picked);
      }
    }

    final totalSeasonDisplayCount = seerrSeasonNumbers.isNotEmpty ? seerrSeasonNumbers.length : regularSeasons.length;

    return FladderDarkScope(
      child: Scaffold(
      backgroundColor: FladderPalette.canvas,
      body: CustomScrollView(
        physics: AppleHig.scrollPhysics(context),
        slivers: [
          SliverToBoxAdapter(
            child: _DetailHeroPreview(
              backdrop: heroBackdrop,
              onPlay: currentEpisode == null
                  ? null
                  : () async {
                      AppleHig.lightHaptic();
                      await currentEpisode.play(context, ref);
                      if (!mounted) return;
                      await widget.onRefresh();
                    },
              onMore: openMoreSheet,
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 4, hRight, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SERIES • IN LIBRARY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: FladderPalette.accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    details.name,
                    style: AppleHig.titleStyle(context, size: 26, weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  _DetailMetadataRow(
                    year: details.overview.yearAired?.toString() ?? details.overview.productionYear?.toString(),
                    parentalRating: details.overview.parentalRating,
                    extraText: totalSeasonDisplayCount > 0
                        ? '$totalSeasonDisplayCount ${totalSeasonDisplayCount == 1 ? 'Season' : 'Seasons'}'
                        : null,
                    mediaStreams: currentEpisode?.mediaStreams,
                  ),
                  if (availabilitySummary != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      availabilitySummary,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: FladderPalette.textPrimary,
                        fontFeatures: AppleHig.tabularNumbers,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: FladderPalette.textPrimary,
                        foregroundColor: FladderPalette.canvas,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: currentEpisode == null
                          ? null
                          : () async {
                              AppleHig.lightHaptic();
                              await currentEpisode.play(context, ref);
                              if (!mounted) return;
                              await widget.onRefresh();
                            },
                      icon: const Icon(LucideIcons.play, size: 17),
                      label: Text(
                        playCtaLabel,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -0.2),
                      ),
                    ),
                  ),
                  if (canDownloadCurrentEpisode) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FladderPalette.surface3,
                          foregroundColor: FladderPalette.textPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () async {
                          AppleHig.lightHaptic();
                          if (currentEpSynced != null) {
                            context.router.push(const SyncedRoute());
                          } else {
                            await ref.read(syncProvider.notifier).addSyncItem(context, currentEpisode);
                          }
                        },
                        icon: Icon(
                          currentEpSynced != null ? LucideIcons.check : LucideIcons.download,
                          size: 18,
                        ),
                        label: Text(
                          downloadCtaLabel,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: -0.2),
                        ),
                      ),
                    ),
                  ],
                  if (details.overview.summary.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    ExpandingText(text: details.overview.summary),
                  ],
                  if (details.overview.people.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Starring: ${details.overview.people.take(4).map((p) => p.name).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 12.5),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (hasSeerrWatchlist)
                        Expanded(
                          child: _DetailActionItem(
                            icon: inSeerrWatchlist ? LucideIcons.check : LucideIcons.plus,
                            label: inSeerrWatchlist ? 'In Watchlist' : 'Watchlist',
                            active: inSeerrWatchlist,
                            onTap: () async {
                              try {
                                await ref.read(seerrDashboardSummaryProvider.notifier).toggleWatchlist(seerrPoster);
                              } catch (_) {
                                if (context.mounted) {
                                  FladderSnack.show('Could not update Seerr Watchlist', context: context);
                                }
                              }
                            },
                          ),
                        ),
                      Expanded(
                        child: _DetailActionItem(
                          icon: details.userData.isFavourite ? LucideIcons.heart : LucideIcons.heart,
                          label: details.userData.isFavourite ? 'Favorited' : 'Favorite',
                          active: details.userData.isFavourite,
                          onTap: () async {
                            await ref
                                .read(userProvider.notifier)
                                .setAsFavorite(!details.userData.isFavourite, details.id);
                            if (!mounted) return;
                            await widget.onRefresh();
                          },
                        ),
                      ),
                      if (missingSeasons.isNotEmpty)
                        Expanded(
                          child: _DetailActionItem(
                            icon: LucideIcons.circlePlus,
                            label: 'Request (${missingSeasons.length})',
                            onTap: openSeasonsSheet,
                          ),
                        ),
                      if (!hasSeerrWatchlist || missingSeasons.isEmpty)
                        Expanded(
                          child: _DetailActionItem(
                            icon: LucideIcons.check,
                            label: details.userData.played ? 'Watched' : 'Mark Watched',
                            active: details.userData.played,
                            onTap: () async {
                              await ref.read(userProvider.notifier).markAsPlayed(!details.userData.played, details.id);
                              if (!mounted) return;
                              await widget.onRefresh();
                            },
                          ),
                        ),
                      Expanded(
                        child: canReportIssue
                            ? _DetailActionItem(
                                icon: LucideIcons.flag,
                                label: 'Report Issue',
                                onTap: () => showSeerrReportIssueDialog(
                                  context: context,
                                  title: details.name,
                                  mediaType: SeerrMediaType.tvshow,
                                  tmdbId: details.tmdbId,
                                  tvdbId: details.tvdbId,
                                  availableSeasons: details.seasons?.map((s) => s.season).toList(),
                                ),
                              )
                            : _DetailActionItem(
                                icon: LucideIcons.ellipsis,
                                label: 'More',
                                onTap: openMoreSheet,
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 18, hRight, 14),
              child: _SegmentedUnderlineTabs<_SeriesDetailTab>(
                selected: _activeTab,
                onSelected: (tab) => setState(() => _activeTab = tab),
                tabs: const [
                  (_SeriesDetailTab.episodes, 'Episodes'),
                  (_SeriesDetailTab.moreLikeThis, 'More Like This'),
                  (_SeriesDetailTab.details, 'Details & Info'),
                ],
              ),
            ),
          ),
          if (_activeTab == _SeriesDetailTab.episodes) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 14),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runAlignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (activeSeason != null || missingSeasons.isNotEmpty)
                      FladderPillChip(
                        label: activeSeason == null
                            ? 'Seasons'
                            : (activeSeason == 0 ? 'Specials' : 'Season $activeSeason'),
                        trailingIcon: LucideIcons.chevronDown,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        onTap: openSeasonsSheet,
                      ),
                    if (missingSeasons.isNotEmpty)
                      FladderPillChip(
                        label: _missingSeasonRangeLabel(missingSeasons),
                        trailingIcon: LucideIcons.chevronRight,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        onTap: openSeasonsSheet,
                      ),
                  ],
                ),
              ),
            ),
            if (seasonEpisodes.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
                  child: Center(
                    child: Text(
                      activeSeason == null
                          ? 'No episodes available'
                          : (activeSeason == 0 ? 'No specials available' : 'No episodes in Season $activeSeason'),
                      style: AppleHig.metaStyle(),
                    ),
                  ),
                ),
              )
            else
              SliverList.separated(
                itemCount: seasonEpisodes.length,
                separatorBuilder: (_, _) => const SizedBox(height: 16),
                itemBuilder: (context, index) {
                  final ep = seasonEpisodes[index];
                  final progressFraction = (ep.progress / 100).clamp(0.0, 1.0);
                  final runtimeStr = _formatRuntime(ep.overview.runTime);
                  final watchedMins = ep.overview.runTime != null && ep.progress > 0
                      ? ((ep.overview.runTime!.inMinutes * (ep.progress / 100)).round())
                      : 0;
                  final subLine = [
                    if (runtimeStr.isNotEmpty) runtimeStr,
                    if (watchedMins > 0 && ep.progress < 95) '${watchedMins}m watched',
                    if (ep.userData.played) 'Watched',
                  ].join(' • ');

                  return Padding(
                    padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () async {
                        AppleHig.lightHaptic();
                        await ep.play(context, ref);
                        if (!mounted) return;
                        await widget.onRefresh();
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 118,
                                height: 68,
                                decoration: BoxDecoration(
                                  color: FladderPalette.surface1,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: FladderPalette.borderHairline),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    FladderImage(
                                      image: ep.images?.primary ?? heroBackdrop,
                                      fit: BoxFit.cover,
                                    ),
                                    Center(
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        decoration: BoxDecoration(
                                          color: const Color(0x99000000),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: const Color(0xCCFFFFFF), width: 1.25),
                                        ),
                                        child: const Padding(
                                          padding: EdgeInsets.only(left: 1.5),
                                          child: Icon(LucideIcons.play, size: 12, color: FladderPalette.textPrimary),
                                        ),
                                      ),
                                    ),
                                    if (progressFraction > 0)
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          height: 3,
                                          color: const Color(0x4DFFFFFF),
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: progressFraction,
                                            child: Container(color: FladderPalette.accent),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${ep.episode}. ${ep.name}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: FladderPalette.textPrimary,
                                        height: 1.2,
                                      ),
                                    ),
                                    if (subLine.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(subLine, style: AppleHig.metaStyle(size: 12)),
                                    ],
                                  ],
                                ),
                              ),
                              Consumer(
                                builder: (context, itemRef, _) {
                                  final epSynced = itemRef.watch(syncedItemProvider(ep)).value;
                                  final canDownloadEp = epSynced != null || (canDownload && ep.canDownload == true);
                                  if (!canDownloadEp) return const SizedBox.shrink();
                                  return FladderCircularIconButton(
                                    icon: epSynced != null ? LucideIcons.check : LucideIcons.download,
                                    tooltip: epSynced != null ? 'Downloaded' : 'Download episode',
                                    iconSize: 18,
                                    iconColor:
                                        epSynced != null ? FladderPalette.textPrimary : FladderPalette.textSecondary,
                                    onTap: () async {
                                      if (epSynced != null) {
                                        FladderSnack.show('Already downloaded offline', context: context);
                                      } else {
                                        await itemRef.read(syncProvider.notifier).addSyncItem(context, ep);
                                      }
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                          if (ep.overview.summary.isNotEmpty) ...[
                            const SizedBox(height: 7),
                            Text(
                              ep.overview.summary,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: FladderPalette.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
          ] else if (_activeTab == _SeriesDetailTab.moreLikeThis) ...[
            _MoreLikeThisSliver(
              libraryRelated: details.related,
              seerrRelated: [...details.seerrRecommended, ...details.seerrRelated],
            ),
          ] else ...[
            _DetailsInfoSliver(
              item: details,
              seerrPoster: seerrPoster,
            ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: bottomInset + 36)),
        ],
      ),
    ),
    );
  }
}

/// Unified Netflix-faithful + Apple HIG Movie detail screen for mobile.
class MobileMovieDetailView extends ConsumerStatefulWidget {
  final MovieModel details;
  final Future<void> Function() onRefresh;
  final List<ItemAction> Function(BuildContext context) extraActions;

  const MobileMovieDetailView({
    required this.details,
    required this.onRefresh,
    required this.extraActions,
    super.key,
  });

  @override
  ConsumerState<MobileMovieDetailView> createState() => _MobileMovieDetailViewState();
}

class _MobileMovieDetailViewState extends ConsumerState<MobileMovieDetailView> {
  _MovieDetailTab _activeTab = _MovieDetailTab.moreLikeThis;

  @override
  void didUpdateWidget(covariant MobileMovieDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.details.id != widget.details.id) {
      _activeTab = _MovieDetailTab.moreLikeThis;
    }
  }

  String _formatRuntime(Duration? d) {
    if (d == null || d.inMinutes <= 0) return '';
    final hrs = d.inHours;
    final mins = d.inMinutes % 60;
    return hrs > 0 ? '${hrs}h ${mins}m' : '${mins}m';
  }

  @override
  Widget build(BuildContext context) {
    final details = widget.details;
    final seerrCreds = ref.watch(userProvider.select((u) => u?.seerrCredentials));
    final seerrConfigured = SeerrHelpers.isConfigured(seerrCreds);
    final isOffline = ref.watch(offlineStateProvider);
    final canDownload = ref.watch(showSyncButtonProviderProvider) && !kIsWeb && !isOffline;
    final seerrUser = (seerrConfigured && !isOffline) ? ref.watch(seerrUserProvider) : null;
    final movieSynced = ref.watch(syncedItemProvider(details)).value;
    final canDownloadMovie = movieSynced != null || (canDownload && details.canDownload == true);

    final seerrKey = details.tmdbId != null ? (tmdbId: details.tmdbId!, mediaType: SeerrMediaType.movie) : null;
    final seerrPoster = seerrKey != null ? ref.watch(itemSeerrPosterProvider(seerrKey)).asData?.value : null;
    final hasSeerrWatchlist = seerrConfigured && !isOffline && seerrPoster != null;
    final inSeerrWatchlist = hasSeerrWatchlist &&
        ref.watch(
          seerrDashboardSummaryProvider.select(
            (s) => s.watchlist.any((w) => w.tmdbId == seerrPoster.tmdbId && w.type == seerrPoster.type),
          ),
        );

    final canReportIssue = seerrConfigured &&
        !isOffline &&
        details.tmdbId != null &&
        seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.createIssues) ||
            seerrUser.hasPermission(SeerrPermission.manageIssues));

    final heroBackdrop = details.images?.backDrop?.firstOrNull ?? details.bannerImage ?? details.getPosters?.primary;
    final mediaPadding = MediaQuery.paddingOf(context);
    final bottomInset = mediaPadding.bottom;
    final hLeft = 16 + mediaPadding.left;
    final hRight = 16 + mediaPadding.right;
    final hasChapters = details.chapters.isNotEmpty;
    final effectiveTab = (!hasChapters && _activeTab == _MovieDetailTab.chapters) ? _MovieDetailTab.details : _activeTab;

    void openMoreSheet() {
      showBottomSheetPill(
        context: context,
        item: details,
        content: (sheetContext, scrollController) => ListView(
          controller: scrollController,
          shrinkWrap: true,
          children: details
              .generateActions(
                context,
                ref,
                exclude: {ItemActions.details},
                otherActions: widget.extraActions(context),
                onDeleteSuccesFully: (_) {
                  if (context.mounted) {
                    context.router.popBack();
                  }
                },
              )
              .listTileItems(sheetContext, useIcons: true),
        ),
      );
    }

    return FladderDarkScope(
      child: Scaffold(
      backgroundColor: FladderPalette.canvas,
      body: CustomScrollView(
        physics: AppleHig.scrollPhysics(context),
        slivers: [
          SliverToBoxAdapter(
            child: _DetailHeroPreview(
              backdrop: heroBackdrop,
              onPlay: () async {
                AppleHig.lightHaptic();
                await details.play(context, ref);
                if (!mounted) return;
                await widget.onRefresh();
              },
              onMore: openMoreSheet,
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 4, hRight, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'MOVIE • IN LIBRARY',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                      color: FladderPalette.accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    details.name,
                    style: AppleHig.titleStyle(context, size: 26, weight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  _DetailMetadataRow(
                    year: details.overview.productionYear?.toString() ?? details.overview.yearAired?.toString(),
                    parentalRating: details.overview.parentalRating,
                    extraText: _formatRuntime(details.overview.runTime),
                    mediaStreams: details.mediaStreams,
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: FladderPalette.textPrimary,
                        foregroundColor: FladderPalette.canvas,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () async {
                        AppleHig.lightHaptic();
                        await details.play(context, ref);
                        if (!mounted) return;
                        await widget.onRefresh();
                      },
                      icon: const Icon(LucideIcons.play, size: 17),
                      label: Text(
                        details.progress > 0 ? 'Resume' : 'Play',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (canDownloadMovie) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FladderPalette.surface3,
                          foregroundColor: FladderPalette.textPrimary,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: () async {
                          AppleHig.lightHaptic();
                          if (movieSynced != null) {
                            context.router.push(const SyncedRoute());
                          } else {
                            await ref.read(syncProvider.notifier).addSyncItem(context, details);
                          }
                        },
                        icon: Icon(movieSynced != null ? LucideIcons.check : LucideIcons.download, size: 18),
                        label: Text(
                          movieSynced != null ? 'Downloaded' : 'Download',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                  if (details.overview.summary.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    ExpandingText(text: details.overview.summary),
                  ],
                  if (details.overview.people.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Starring: ${details.overview.people.take(4).map((p) => p.name).join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 12.5),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (hasSeerrWatchlist)
                        Expanded(
                          child: _DetailActionItem(
                            icon: inSeerrWatchlist ? LucideIcons.check : LucideIcons.plus,
                            label: inSeerrWatchlist ? 'In Watchlist' : 'Watchlist',
                            active: inSeerrWatchlist,
                            onTap: () async {
                              try {
                                await ref.read(seerrDashboardSummaryProvider.notifier).toggleWatchlist(seerrPoster);
                              } catch (_) {
                                if (context.mounted) {
                                  FladderSnack.show('Could not update Seerr Watchlist', context: context);
                                }
                              }
                            },
                          ),
                        ),
                      Expanded(
                        child: _DetailActionItem(
                          icon: LucideIcons.heart,
                          label: details.userData.isFavourite ? 'Favorited' : 'Favorite',
                          active: details.userData.isFavourite,
                          onTap: () async {
                            await ref
                                .read(userProvider.notifier)
                                .setAsFavorite(!details.userData.isFavourite, details.id);
                            if (!mounted) return;
                            await widget.onRefresh();
                          },
                        ),
                      ),
                      Expanded(
                        child: _DetailActionItem(
                          icon: LucideIcons.check,
                          label: details.userData.played ? 'Watched' : 'Mark Watched',
                          active: details.userData.played,
                          onTap: () async {
                            await ref.read(userProvider.notifier).markAsPlayed(!details.userData.played, details.id);
                            if (!mounted) return;
                            await widget.onRefresh();
                          },
                        ),
                      ),
                      Expanded(
                        child: canReportIssue
                            ? _DetailActionItem(
                                icon: LucideIcons.flag,
                                label: 'Report Issue',
                                onTap: () => showSeerrReportIssueDialog(
                                  context: context,
                                  title: details.name,
                                  mediaType: SeerrMediaType.movie,
                                  tmdbId: details.tmdbId,
                                ),
                              )
                            : (seerrConfigured && !isOffline && seerrPoster != null)
                                ? _DetailActionItem(
                                    icon: LucideIcons.circlePlus,
                                    label: 'Seerr',
                                    onTap: () => openSeerrRequestPopup(context, seerrPoster),
                                  )
                                : _DetailActionItem(
                                    icon: LucideIcons.ellipsis,
                                    label: 'More',
                                    onTap: openMoreSheet,
                                  ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 18, hRight, 14),
              child: _SegmentedUnderlineTabs<_MovieDetailTab>(
                selected: effectiveTab,
                onSelected: (tab) => setState(() => _activeTab = tab),
                tabs: [
                  const (_MovieDetailTab.moreLikeThis, 'More Like This'),
                  if (hasChapters) const (_MovieDetailTab.chapters, 'Chapters'),
                  const (_MovieDetailTab.details, 'Details & Info'),
                ],
              ),
            ),
          ),
          if (effectiveTab == _MovieDetailTab.moreLikeThis)
            _MoreLikeThisSliver(
              libraryRelated: details.related,
              seerrRelated: [...details.seerrRecommended, ...details.seerrRelated],
            )
          else if (effectiveTab == _MovieDetailTab.chapters && hasChapters)
            SliverList.separated(
              itemCount: details.chapters.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final ch = details.chapters[index];
                final mins = ch.startPosition.inMinutes;
                final secs = (ch.startPosition.inSeconds % 60).toString().padLeft(2, '0');
                return Padding(
                  padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
                  child: Material(
                    color: FladderPalette.surface2,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () async {
                        AppleHig.lightHaptic();
                        await details.play(context, ref, startPosition: ch.startPosition);
                        if (!mounted) return;
                        await widget.onRefresh();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.play, size: 15, color: FladderPalette.textPrimary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                ch.name,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  color: FladderPalette.textPrimary,
                                ),
                              ),
                            ),
                            Text('$mins:$secs', style: AppleHig.metaStyle(size: 12.5)),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          else
            _DetailsInfoSliver(item: details, seerrPoster: seerrPoster),
          SliverToBoxAdapter(child: SizedBox(height: bottomInset + 36)),
        ],
      ),
    ),
    );
  }
}

class _DetailHeroPreview extends StatelessWidget {
  final ImageData? backdrop;
  final VoidCallback? onPlay;
  final VoidCallback onMore;

  const _DetailHeroPreview({
    required this.backdrop,
    required this.onPlay,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: 230 + topInset,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          FladderImage(image: backdrop, fit: BoxFit.cover),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x99000000),
                  Colors.transparent,
                  Color(0xCC000000),
                  FladderPalette.canvas,
                ],
                stops: [0.0, 0.35, 0.82, 1.0],
              ),
            ),
          ),
          if (onPlay != null)
            Center(
              child: Padding(
                padding: EdgeInsets.only(top: topInset * 0.4),
                child: GestureDetector(
                  onTap: onPlay,
                  child: Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
                    ),
                    child: const Padding(
                      padding: EdgeInsets.only(left: 3),
                      child: Icon(LucideIcons.play, size: 22, color: FladderPalette.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            top: topInset + 4,
            left: 8 + MediaQuery.paddingOf(context).left,
            right: 8 + MediaQuery.paddingOf(context).right,
            child: Row(
              children: [
                FladderCircularIconButton(
                  icon: LucideIcons.chevronLeft,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  visualSize: 34,
                  iconSize: 20,
                  backgroundColor: FladderPalette.glassButtonFill,
                  borderColor: FladderPalette.borderHairline,
                  onTap: () => context.router.popBack(),
                ),
                const Spacer(),
                FladderCircularIconButton(
                  icon: LucideIcons.ellipsis,
                  tooltip: 'More options',
                  visualSize: 34,
                  iconSize: 18,
                  backgroundColor: FladderPalette.glassButtonFill,
                  borderColor: FladderPalette.borderHairline,
                  onTap: onMore,
                ),
                const SizedBox(width: 2),
                FladderCircularIconButton(
                  icon: LucideIcons.x,
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  visualSize: 34,
                  iconSize: 18,
                  backgroundColor: FladderPalette.glassButtonFill,
                  borderColor: FladderPalette.borderHairline,
                  onTap: () => context.router.popBack(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailMetadataRow extends StatelessWidget {
  final String? year;
  final String? parentalRating;
  final String? extraText;
  final MediaStreamsModel? mediaStreams;

  const _DetailMetadataRow({
    this.year,
    this.parentalRating,
    this.extraText,
    this.mediaStreams,
  });

  @override
  Widget build(BuildContext context) {
    final badges = <Widget>[];
    if (year != null && year!.isNotEmpty) {
      badges.add(Text(year!, style: AppleHig.metaStyle(size: 13)));
    }
    if (parentalRating != null && parentalRating!.isNotEmpty) {
      badges.add(_MetaOutlinePill(label: parentalRating!));
    }
    if (extraText != null && extraText!.isNotEmpty) {
      badges.add(Text(extraText!, style: AppleHig.metaStyle(size: 13)));
    }
    final streams = mediaStreams;
    if (streams != null) {
      final video = streams.videoStreams.firstOrNull;
      final audio = streams.audioStreams.firstOrNull;
      if (video != null && video.height > 0) {
        final height = video.height;
        badges.add(_MetaOutlinePill(label: height >= 2000 ? '4K' : height >= 1000 ? '1080p' : '${height}p'));
      }
      final channels = audio?.channels;
      if (channels != null && channels >= 6) {
        badges.add(_MetaOutlinePill(label: channels >= 8 ? '7.1' : '5.1'));
      }
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: badges,
    );
  }
}

class _MetaOutlinePill extends StatelessWidget {
  final String label;
  const _MetaOutlinePill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: FladderPalette.surface2,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: FladderPalette.borderSubtle),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: FladderPalette.textPrimary,
          fontFeatures: AppleHig.tabularNumbers,
        ),
      ),
    );
  }
}

class _DetailActionItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _DetailActionItem({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        AppleHig.lightHaptic();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: active ? FladderPalette.accent : FladderPalette.textPrimary,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: active ? FladderPalette.textPrimary : FladderPalette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentedUnderlineTabs<T> extends StatelessWidget {
  final T selected;
  final List<(T, String)> tabs;
  final ValueChanged<T> onSelected;

  const _SegmentedUnderlineTabs({
    required this.selected,
    required this.tabs,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: FladderPalette.borderHairline, width: 1)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (value, label) in tabs) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  AppleHig.selectionHaptic();
                  onSelected(value);
                },
                child: Container(
                  padding: const EdgeInsets.only(top: 10, bottom: 6, right: 20),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: value == selected ? FladderPalette.accent : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: value == selected ? FontWeight.w700 : FontWeight.w500,
                      color: value == selected ? FladderPalette.textPrimary : FladderPalette.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MoreLikeThisSliver extends StatelessWidget {
  final List<ItemBaseModel> libraryRelated;
  final List<SeerrDashboardPosterModel> seerrRelated;

  const _MoreLikeThisSliver({
    required this.libraryRelated,
    required this.seerrRelated,
  });

  @override
  Widget build(BuildContext context) {
    final total = libraryRelated.length + seerrRelated.length;
    if (total == 0) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Center(child: Text('No recommendations available yet', style: AppleHig.metaStyle())),
        ),
      );
    }

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid.builder(
        itemCount: total,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.67,
        ),
        itemBuilder: (context, index) {
          if (index < libraryRelated.length) {
            final item = libraryRelated[index];
            return GestureDetector(
              onTap: () {
                AppleHig.selectionHaptic();
                item.navigateTo(context);
              },
              child: Container(
                decoration: BoxDecoration(
                  color: FladderPalette.surface1,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: FladderImage(image: item.getPosters?.primary ?? item.bannerImage, fit: BoxFit.cover),
              ),
            );
          }

          final poster = seerrRelated[index - libraryRelated.length];
          return GestureDetector(
            onTap: () {
              AppleHig.selectionHaptic();
              final localModel = poster.itemBaseModel;
              if (poster.jellyfinItemId != null &&
                  poster.mediaStatus == SeerrMediaStatus.available &&
                  localModel != null) {
                localModel.navigateTo(context);
              } else {
                context.router.push(
                  SeerrDetailsRoute(
                    mediaType: poster.type.name,
                    tmdbId: poster.tmdbId,
                    poster: poster,
                  ),
                );
              }
            },
            child: Container(
              decoration: BoxDecoration(
                color: FladderPalette.surface1,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: FladderPalette.borderHairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FladderImage(image: poster.images.primary, fit: BoxFit.cover),
                  if (poster.mediaStatus != SeerrMediaStatus.available)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xCC000000),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: FladderPalette.borderStrong),
                        ),
                        child: const Text(
                          'SEERR',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: FladderPalette.textPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetailsInfoSliver extends StatelessWidget {
  final ItemBaseModel item;
  final SeerrDashboardPosterModel? seerrPoster;

  const _DetailsInfoSliver({
    required this.item,
    required this.seerrPoster,
  });

  @override
  Widget build(BuildContext context) {
    final genres = item.overview.genres;
    final studios = item.overview.studios.map((s) => s.name).toList();
    final people = item.overview.people.take(10).toList();

    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (genres.isNotEmpty) ...[
              Text('Genres', style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 12)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final g in genres) FladderPillChip(label: g)],
              ),
              const SizedBox(height: 16),
            ],
            if (studios.isNotEmpty) ...[
              Text('Studios', style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 12)),
              const SizedBox(height: 4),
              Text(
                studios.join(' • '),
                style: const TextStyle(fontSize: 14, color: FladderPalette.textPrimary),
              ),
              const SizedBox(height: 16),
            ],
            if (people.isNotEmpty) ...[
              Text('Cast & Crew', style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in people)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: FladderPalette.surface2,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: FladderPalette.borderHairline),
                      ),
                      child: Text(
                        p.role.isNotEmpty ? '${p.name} • ${p.role}' : p.name,
                        style: const TextStyle(fontSize: 12.5, color: FladderPalette.textPrimary),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
