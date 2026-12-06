import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/home_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/library_search/library_search_options.dart';
import 'package:fladder/models/settings/home_settings_model.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/dashboard_mode_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/providers/window_title_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/seerr/widgets/seerr_requests_sheet.dart';
import 'package:fladder/screens/shared/detail_scaffold.dart' show getDominantColor;
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/custom_cache_manager.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:fladder/util/item_base_model/play_item_helpers.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/seerr_helpers.dart';
import 'package:fladder/widgets/shared/item_actions.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';

enum _HomeCategoryFilter { all, shows, movies }

class MobileHomeView extends ConsumerStatefulWidget {
  final HomeModel dashboardData;
  final List<ItemBaseModel> homeCarouselItems;
  final List<ItemBaseModel> combinedItems;
  final List<DashboardSorting> visibleSections;
  final HomeSettingsModel homeSettings;
  final Future<void> Function() onRefresh;

  const MobileHomeView({
    required this.dashboardData,
    required this.homeCarouselItems,
    required this.combinedItems,
    required this.visibleSections,
    required this.homeSettings,
    required this.onRefresh,
    super.key,
  });

  @override
  ConsumerState<MobileHomeView> createState() => _MobileHomeViewState();
}

class _MobileHomeViewState extends ConsumerState<MobileHomeView> {
  _HomeCategoryFilter _filter = _HomeCategoryFilter.all;
  Color? _ambientTint;
  String? _lastTintImageKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onRefresh();
    });
  }

  void _updateAmbientTint(ImageData? imageData) {
    final key = imageData?.key;
    if (key == _lastTintImageKey) return;
    _lastTintImageKey = key;
    if (imageData == null || imageData.path.isEmpty) {
      if (_ambientTint != null && mounted) {
        setState(() => _ambientTint = null);
      }
      return;
    }
    final provider = CachedNetworkImageProvider(
      imageData.path,
      cacheKey: imageData.key,
      cacheManager: CustomCacheManager.instance,
    );
    getDominantColor(provider).then((color) {
      if (!mounted || _lastTintImageKey != key) return;
      if (color != null) {
        final hsl = HSLColor.fromColor(color);
        final restrained = hsl
            .withSaturation((hsl.saturation * 0.65).clamp(0.0, 0.55))
            .withLightness(hsl.lightness.clamp(0.18, 0.34))
            .toColor();
        setState(() => _ambientTint = restrained);
      }
    });
  }

  bool _matchesFilter(ItemBaseModel item) {
    return switch (_filter) {
      _HomeCategoryFilter.all => true,
      _HomeCategoryFilter.shows => item is SeriesModel || item is EpisodeModel,
      _HomeCategoryFilter.movies => item is MovieModel,
    };
  }

  bool _viewMatchesFilter(ViewModel view) {
    return switch (_filter) {
      _HomeCategoryFilter.all => view.collectionType != CollectionType.livetv,
      _HomeCategoryFilter.shows => view.collectionType == CollectionType.tvshows,
      _HomeCategoryFilter.movies => view.collectionType == CollectionType.movies,
    };
  }

  Future<void> _openLibrariesSheet(BuildContext context, List<ViewModel> views) async {
    AppleHig.selectionHaptic();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: FladderPalette.surface1,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FladderSheetHeader(
                title: context.localized.library(2),
                subtitle: '${views.length} libraries on this server',
              ),
              const Divider(height: 1, color: FladderPalette.borderHairline),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                  itemCount: views.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, index) {
                    final view = views[index];
                    return Material(
                      color: FladderPalette.surface2,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          AppleHig.selectionHaptic();
                          Navigator.of(sheetContext).pop();
                          if (view.collectionType == CollectionType.livetv) {
                            LiveTvRoute().navigate(context);
                            return;
                          }
                          context.router.push(LibrarySearchRoute(parentId: [view.id]));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: FladderPalette.borderHairline),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: FladderPalette.surface3,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  _iconForCollection(view.collectionType),
                                  size: 18,
                                  color: FladderPalette.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  view.name,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: FladderPalette.textPrimary,
                                  ),
                                ),
                              ),
                              const Icon(
                                LucideIcons.chevronRight,
                                size: 18,
                                color: FladderPalette.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  IconData _iconForCollection(CollectionType type) {
    return switch (type) {
      CollectionType.tvshows => LucideIcons.tv,
      CollectionType.movies => LucideIcons.film,
      CollectionType.music => LucideIcons.music,
      CollectionType.books => LucideIcons.bookOpen,
      CollectionType.livetv => LucideIcons.radio,
      CollectionType.homevideos || CollectionType.photos => LucideIcons.image,
      CollectionType.boxsets => LucideIcons.layers,
      _ => LucideIcons.folder,
    };
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider);
    final viewsState = ref.watch(viewsProvider);
    final activeDownloads = ref.watch(activeDownloadTasksProvider.select((v) => v.length));
    final canDownload = ref.watch(showSyncButtonProviderProvider);
    final seerrConfigured = SeerrHelpers.isConfigured(user?.seerrCredentials);
    final seerrSummary = seerrConfigured ? ref.watch(seerrDashboardSummaryProvider) : null;
    final hasSeerrAlert = (seerrSummary?.requestCount?.pending ?? 0) > 0 || (seerrSummary?.issueCount?.open ?? 0) > 0;

    final filteredCarousel = widget.homeCarouselItems.where(_matchesFilter).toList();
    final filteredResume = widget.dashboardData.resumeVideo.where(_matchesFilter).toList();
    final filteredNextUp = widget.dashboardData.nextUpWithoutResume.where(_matchesFilter).toList();
    final filteredCombined = widget.combinedItems.where(_matchesFilter).toList();
    final filteredViews =
        viewsState.dashboardViews.where((v) => v.recentlyAdded.isNotEmpty && _viewMatchesFilter(v)).toList();

    final ItemBaseModel? heroItem = filteredCarousel.firstOrNull ??
        filteredResume.firstOrNull ??
        filteredNextUp.firstOrNull ??
        filteredViews.firstOrNull?.recentlyAdded.firstOrNull;

    final ImageData? heroImage = heroItem?.getPosters?.primary ?? heroItem?.bannerImage;
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateAmbientTint(heroImage));

    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final controller = AdaptiveLayout.scrollOf(context, HomeTabs.dashboard);
    final userName = user?.name ?? '';

    final continueItems = switch (widget.homeSettings.nextUp) {
      HomeNextUp.combined => filteredCombined,
      HomeNextUp.nextUp => filteredNextUp,
      HomeNextUp.cont || HomeNextUp.separate => filteredResume,
    };

    final sections = <Widget>[
      if (heroItem != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: _FeaturedHeroCard(
              item: heroItem,
              onChanged: widget.onRefresh,
            ),
          ),
        ),
      if (continueItems.isNotEmpty)
        SliverToBoxAdapter(
          child: _ContinueWatchingSection(
            title: userName.isNotEmpty
                ? 'Continue Watching for $userName'
                : context.localized.dashboardContinueWatching,
            items: continueItems,
            onRefresh: widget.onRefresh,
          ),
        ),
      if (widget.homeSettings.nextUp == HomeNextUp.separate && filteredNextUp.isNotEmpty)
        SliverToBoxAdapter(
          child: _PosterShelfSection(
            title: context.localized.nextUp,
            items: filteredNextUp,
            showProgress: false,
          ),
        ),
      if (_filter == _HomeCategoryFilter.all && widget.dashboardData.activePrograms.isNotEmpty)
        SliverToBoxAdapter(
          child: _PosterShelfSection(
            title: context.localized.activeTvChannels,
            items: widget.dashboardData.activePrograms,
            onHeaderTap: () => LiveTvRoute().navigate(context),
          ),
        ),
      for (final view in filteredViews)
        SliverToBoxAdapter(
          child: _PosterShelfSection(
            title: context.localized.dashboardRecentlyAdded(view.name),
            items: view.recentlyAdded,
            onHeaderTap: () {
              context.router.push(
                LibrarySearchRoute(
                  parentId: [view.id],
                  types: switch (view.collectionType) {
                    CollectionType.tvshows => {FladderItemType.episode: true},
                    _ => {},
                  },
                  sortingOptions: switch (view.collectionType) {
                    CollectionType.books ||
                    CollectionType.boxsets ||
                    CollectionType.folders ||
                    CollectionType.music =>
                      SortingOptions.dateLastContentAdded,
                    _ => SortingOptions.dateAdded,
                  },
                  sortOrder: SortingOrder.descending,
                  recursive: true,
                ),
              );
            },
          ),
        ),
      if (_filter == _HomeCategoryFilter.all)
        for (final dashboardFilter in widget.dashboardData.dashboardFilters)
          if (dashboardFilter.items.isNotEmpty)
            SliverToBoxAdapter(
              child: _PosterShelfSection(
                title: dashboardFilter.filter.name,
                items: dashboardFilter.items,
                onHeaderTap: () => dashboardFilter.filter.navigateTo(context),
              ),
            ),
    ];

    return Container(
      color: FladderPalette.canvas,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 460,
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      (_ambientTint ?? const Color(0xFF281812)).withValues(alpha: 0.45),
                      (_ambientTint ?? const Color(0xFF180F0B)).withValues(alpha: 0.16),
                      FladderPalette.canvas,
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          CustomScrollView(
            controller: controller,
            physics: AppleHig.scrollPhysics(context),
            slivers: [
              if (AppleHig.isApplePlatform(context))
                CupertinoSliverRefreshControl(
                  onRefresh: widget.onRefresh,
                ),
              SliverToBoxAdapter(child: SizedBox(height: topInset + 6)),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 10),
                  child: Row(
                    children: [
                      FladderCircularIconButton(
                        icon: LucideIcons.menu,
                        tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
                        onTap: Scaffold.of(context).openDrawer,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Home',
                        style: AppleHig.titleStyle(context, size: 22),
                      ),
                      const Spacer(),
                      if (canDownload && !kIsWeb)
                        FladderCircularIconButton(
                          icon: LucideIcons.download,
                          tooltip: context.localized.navigationSync,
                          showBadgeDot: activeDownloads > 0,
                          onTap: () => context.router.push(const SyncedRoute()),
                        ),
                      FladderCircularIconButton(
                        icon: LucideIcons.bell,
                        tooltip: seerrConfigured ? 'Seerr Requests & Issues' : context.localized.settings,
                        showBadgeDot: hasSeerrAlert,
                        onTap: () {
                          if (seerrConfigured) {
                            showSeerrRequestsDashboardSheet(context: context);
                          } else {
                            context.router.push(const SettingsRoute());
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 38,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      FladderPillChip(
                        label: 'Shows',
                        selected: _filter == _HomeCategoryFilter.shows,
                        onTap: () => setState(() {
                          _filter = _filter == _HomeCategoryFilter.shows
                              ? _HomeCategoryFilter.all
                              : _HomeCategoryFilter.shows;
                        }),
                      ),
                      const SizedBox(width: 8),
                      FladderPillChip(
                        label: 'Movies',
                        selected: _filter == _HomeCategoryFilter.movies,
                        onTap: () => setState(() {
                          _filter = _filter == _HomeCategoryFilter.movies
                              ? _HomeCategoryFilter.all
                              : _HomeCategoryFilter.movies;
                        }),
                      ),
                      const SizedBox(width: 8),
                      FladderPillChip(
                        label: 'Music',
                        selected: false,
                        onTap: () {
                          ref.read(musicDashboardModeProvider.notifier).state = true;
                          ref.read(windowTitleProvider.notifier).refreshTitle();
                        },
                      ),
                      if (viewsState.views.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        FladderPillChip(
                          label: context.localized.library(2),
                          trailingIcon: LucideIcons.chevronDown,
                          onTap: () => _openLibrariesSheet(context, viewsState.views),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              ...sections,
              if (sections.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: widget.dashboardData.loading
                          ? const FladderAdaptiveSpinner()
                          : Column(
                              children: [
                                Text(context.localized.noItemsToShow),
                                TextButton(onPressed: widget.onRefresh, child: Text(context.localized.refresh)),
                              ],
                            ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(child: SizedBox(height: bottomInset + 108)),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeaturedHeroCard extends ConsumerWidget {
  final ItemBaseModel item;
  final Future<void> Function() onChanged;

  const _FeaturedHeroCard({
    required this.item,
    required this.onChanged,
  });

  String _playLabel(BuildContext context) {
    if (item is EpisodeModel) {
      final ep = item as EpisodeModel;
      final code = 'S${ep.season}:E${ep.episode}';
      return ep.progress > 0 ? 'Resume $code' : 'Play $code';
    }
    if (item.progress > 0) {
      return 'Resume';
    }
    return 'Play';
  }

  String _metaLine() {
    final parts = <String>[];
    final genres = item.overview.genres;
    if (genres.isNotEmpty) {
      parts.addAll(genres.take(3));
    }
    if (item is EpisodeModel) {
      final ep = item as EpisodeModel;
      parts.add('S${ep.season}:E${ep.episode}');
    } else if (item.overview.productionYear != null) {
      parts.add('${item.overview.productionYear}');
    } else if (item.overview.yearAired != null) {
      parts.add('${item.overview.yearAired}');
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool isFav = item.userData.isFavourite;
    final ImageData? posterImage = item.getPosters?.primary ?? item.bannerImage;
    final ImageData? logoImage = item.tvPosterLogo;
    final String displayTitle = item is EpisodeModel ? ((item as EpisodeModel).seriesName ?? item.name) : item.name;
    final String metaLine = _metaLine();

    return GestureDetector(
      onTap: () {
        AppleHig.selectionHaptic();
        if (item is EpisodeModel && item.parentId != null) {
          item.parentBaseModel.navigateTo(context);
        } else {
          item.navigateTo(context);
        }
      },
      child: AspectRatio(
        aspectRatio: 0.74,
        child: Container(
          decoration: BoxDecoration(
            color: FladderPalette.surface1,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: FladderPalette.borderSubtle, width: 1),
            boxShadow: const [
              BoxShadow(
                color: Color(0x99000000),
                blurRadius: 28,
                offset: Offset(0, 14),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FladderImage(
                image: posterImage,
                fit: BoxFit.cover,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0x18000000),
                      Color(0xBB000000),
                      Color(0xF0000000),
                    ],
                    stops: [0.0, 0.45, 0.78, 1.0],
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (logoImage != null)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 68, maxWidth: 260),
                        child: FladderImage(
                          image: logoImage,
                          fit: BoxFit.contain,
                          disableBlur: true,
                        ),
                      )
                    else
                      Text(
                        displayTitle,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: FladderPalette.textPrimary,
                          letterSpacing: -0.6,
                          height: 1.08,
                        ),
                      ),
                    if (metaLine.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        metaLine,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xE6FFFFFF),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: FladderPalette.textPrimary,
                                foregroundColor: FladderPalette.canvas,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              onPressed: () async {
                                AppleHig.lightHaptic();
                                await item.play(context, ref);
                                await onChanged();
                              },
                              icon: const Icon(LucideIcons.play, size: 16),
                              label: Text(
                                _playLabel(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xCC232326),
                                foregroundColor: FladderPalette.textPrimary,
                                side: const BorderSide(color: FladderPalette.borderSubtle),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              onPressed: () async {
                                AppleHig.lightHaptic();
                                final targetId = item is EpisodeModel ? (item.parentId ?? item.id) : item.id;
                                await ref.read(userProvider.notifier).setAsFavorite(!isFav, targetId);
                                await onChanged();
                              },
                              icon: Icon(isFav ? LucideIcons.check : LucideIcons.plus, size: 17),
                              label: Text(
                                isFav ? 'In My List' : 'My List',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContinueWatchingSection extends ConsumerWidget {
  final String title;
  final List<ItemBaseModel> items;
  final Future<void> Function() onRefresh;

  const _ContinueWatchingSection({
    required this.title,
    required this.items,
    required this.onRefresh,
  });

  String _subtitleFor(ItemBaseModel item) {
    final parts = <String>[];
    if (item is EpisodeModel) {
      parts.add('S${item.season}:E${item.episode}');
    } else {
      parts.add(item.name);
    }
    final runtime = item.overview.runTime;
    if (runtime != null && runtime.inMinutes > 0 && item.progress > 0 && item.progress < 100) {
      final remainingMins = ((runtime.inSeconds * (1 - item.progress / 100)) / 60).round().clamp(1, 999);
      parts.add('${remainingMins}m left');
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(title, style: AppleHig.sectionHeaderStyle(context)),
          ),
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: AppleHig.scrollPhysics(context),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = items[index];
                final progressFraction = (item.progress / 100).clamp(0.0, 1.0);
                final poster = item.getPosters?.primary ?? item.bannerImage;

                return GestureDetector(
                  onTap: () async {
                    AppleHig.lightHaptic();
                    await item.play(context, ref);
                    await onRefresh();
                  },
                  onLongPress: () {
                    AppleHig.mediumHaptic();
                    showBottomSheetPill(
                      context: context,
                      item: item,
                      content: (sheetContext, scrollController) => ListView(
                        controller: scrollController,
                        shrinkWrap: true,
                        children: item.generateActions(context, ref).listTileItems(sheetContext, useIcons: true),
                      ),
                    );
                  },
                  child: SizedBox(
                    width: 114,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: FladderPalette.surface1,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: FladderPalette.borderHairline),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                FladderImage(image: poster, fit: BoxFit.cover),
                                const DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [Colors.transparent, Color(0x88000000)],
                                      stops: [0.55, 1.0],
                                    ),
                                  ),
                                ),
                                Center(
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: const Color(0x99000000),
                                      shape: BoxShape.circle,
                                      border: Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
                                    ),
                                    child: const Padding(
                                      padding: EdgeInsets.only(left: 2),
                                      child: Icon(LucideIcons.play, size: 17, color: FladderPalette.textPrimary),
                                    ),
                                  ),
                                ),
                                if (progressFraction > 0)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      height: 3.5,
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
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _subtitleFor(item),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppleHig.metaStyle(size: 11.5),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterShelfSection extends ConsumerWidget {
  final String title;
  final List<ItemBaseModel> items;
  final VoidCallback? onHeaderTap;
  final bool showProgress;

  const _PosterShelfSection({
    required this.title,
    required this.items,
    this.onHeaderTap,
    this.showProgress = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 16, 10),
            child: GestureDetector(
              onTap: onHeaderTap == null
                  ? null
                  : () {
                      AppleHig.selectionHaptic();
                      onHeaderTap!();
                    },
              behavior: HitTestBehavior.opaque,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppleHig.sectionHeaderStyle(context),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onHeaderTap != null)
                    const Icon(LucideIcons.chevronRight, size: 18, color: FladderPalette.textSecondary),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 164,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: AppleHig.scrollPhysics(context),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = items[index];
                final poster = item.getPosters?.primary ?? item.bannerImage;
                final progressFraction = showProgress ? (item.progress / 100).clamp(0.0, 1.0) : 0.0;

                return GestureDetector(
                  onTap: () {
                    AppleHig.selectionHaptic();
                    item.navigateTo(context);
                  },
                  onLongPress: () {
                    AppleHig.mediumHaptic();
                    showBottomSheetPill(
                      context: context,
                      item: item,
                      content: (sheetContext, scrollController) => ListView(
                        controller: scrollController,
                        shrinkWrap: true,
                        children: item.generateActions(context, ref).listTileItems(sheetContext, useIcons: true),
                      ),
                    );
                  },
                  child: Container(
                    width: 110,
                    decoration: BoxDecoration(
                      color: FladderPalette.surface1,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: FladderPalette.borderHairline),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        FladderImage(
                          image: poster,
                          fit: BoxFit.cover,
                          placeHolder: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Text(
                                item.name,
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: FladderPalette.textSecondary,
                                ),
                              ),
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
