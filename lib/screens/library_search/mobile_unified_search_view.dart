import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_dashboard_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_popup.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:fladder/util/item_base_model/play_item_helpers.dart';
import 'package:fladder/util/seerr_helpers.dart';

enum _SearchScope { all, library, seerr }

class MobileUnifiedSearchView extends ConsumerStatefulWidget {
  final String? initialQuery;

  const MobileUnifiedSearchView({
    this.initialQuery,
    super.key,
  });

  @override
  ConsumerState<MobileUnifiedSearchView> createState() => _MobileUnifiedSearchViewState();
}

class _MobileUnifiedSearchViewState extends ConsumerState<MobileUnifiedSearchView> {
  late final TextEditingController _controller;
  final FocusNode _focusNode = FocusNode();
  Timer? _debounce;

  _SearchScope _scope = _SearchScope.all;
  bool _loading = false;
  int _searchGeneration = 0;

  List<ItemBaseModel> _libraryResults = const [];
  List<SeerrDashboardPosterModel> _seerrResults = const [];

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery ?? '');
    if (_controller.text.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSearch(_controller.text.trim()));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _loading = false;
        _libraryResults = const [];
        _seerrResults = const [];
      });
      return;
    }
    setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 320), () {
      _runSearch(trimmed);
    });
  }

  Future<void> _runSearch(String query) async {
    final generation = ++_searchGeneration;
    final seerrConfigured = SeerrHelpers.isConfigured(ref.read(userProvider)?.seerrCredentials);

    final jellyFuture = _searchJellyfin(query);
    final seerrFuture = seerrConfigured ? _searchSeerr(query) : Future.value(const <SeerrDashboardPosterModel>[]);

    final results = await Future.wait([jellyFuture, seerrFuture]);
    if (!mounted || generation != _searchGeneration) return;

    setState(() {
      _libraryResults = results[0] as List<ItemBaseModel>;
      _seerrResults = results[1] as List<SeerrDashboardPosterModel>;
      _loading = false;
    });
  }

  Future<List<ItemBaseModel>> _searchJellyfin(String query) async {
    try {
      final response = await ref.read(jellyApiProvider).itemsGet(
            searchTerm: query,
            recursive: true,
            includeItemTypes: const [
              BaseItemKind.series,
              BaseItemKind.movie,
              BaseItemKind.boxset,
            ],
            limit: 24,
            fields: const [
              ItemFields.overview,
              ItemFields.providerids,
              ItemFields.genres,
              ItemFields.childcount,
            ],
          );
      return response.body?.items ?? const [];
    } catch (_) {
      return const [];
    }
  }

  Future<List<SeerrDashboardPosterModel>> _searchSeerr(String query) async {
    try {
      final seerrApi = ref.read(seerrApiProvider);
      final response = await seerrApi.search(query: query, page: 1);
      final raw = response.body?.results ?? const <SeerrDiscoverItem>[];
      return raw
          .map(seerrApi.posterFromDiscoverItem)
          .nonNulls
          .where((p) => p.type == SeerrMediaType.movie || p.type == SeerrMediaType.tvshow)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  double? _downloadPercent(SeerrDashboardPosterModel poster) {
    final downloads = [
      ...?poster.mediaInfo?.downloadStatus,
      ...?poster.mediaInfo?.downloadStatus4k,
    ];
    if (downloads.isEmpty) return null;
    double totalSize = 0;
    double totalLeft = 0;
    for (final d in downloads) {
      final sz = d.size ?? 0;
      if (sz > 0) {
        totalSize += sz;
        totalLeft += (d.sizeLeft ?? 0).clamp(0, sz);
      }
    }
    if (totalSize <= 0) return null;
    return (((totalSize - totalLeft) / totalSize) * 100).clamp(0, 100);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider);
    final seerrConfigured = SeerrHelpers.isConfigured(user?.seerrCredentials);
    final seerrDashboard = seerrConfigured ? ref.watch(seerrDashboardProvider) : null;
    final views = ref.watch(viewsProvider).dashboardViews;

    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final query = _controller.text.trim();

    final libraryTmdbIds = <int>{};
    final libraryItemIds = <String>{};
    final seerrByTmdb = <int, SeerrDashboardPosterModel>{};
    for (final s in _seerrResults) {
      seerrByTmdb[s.tmdbId] = s;
    }
    for (final item in _libraryResults) {
      libraryItemIds.add(item.id);
      if (item.tmdbId != null) libraryTmdbIds.add(item.tmdbId!);
    }

    final deduplicatedSeerr = _seerrResults.where((poster) {
      final inLibByTmdb = libraryTmdbIds.contains(poster.tmdbId);
      final inLibById = poster.jellyfinItemId != null && libraryItemIds.contains(poster.jellyfinItemId);
      return !(inLibByTmdb || inLibById);
    }).toList();

    final showLibrary = _scope == _SearchScope.all || _scope == _SearchScope.library;
    final showSeerr = seerrConfigured && (_scope == _SearchScope.all || _scope == _SearchScope.seerr);

    final trendingSeerr = seerrDashboard?.trending ?? const <SeerrDashboardPosterModel>[];
    final recentLibrary = views.expand((v) => v.recentlyAdded).take(12).toList();

    return Container(
      color: FladderPalette.canvas,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: AppleHig.scrollPhysics(context),
        slivers: [
          SliverToBoxAdapter(child: SizedBox(height: topInset + 10)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Container(
                height: 44,
                decoration: BoxDecoration(
                  color: FladderPalette.surface2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    const Icon(LucideIcons.search, size: 18, color: FladderPalette.textSecondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focusNode,
                        onChanged: _onQueryChanged,
                        onSubmitted: (val) => _runSearch(val.trim()),
                        textInputAction: TextInputAction.search,
                        cursorColor: FladderPalette.accent,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: FladderPalette.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: seerrConfigured ? 'Search library & Seerr...' : 'Search shows & movies...',
                          hintStyle: const TextStyle(
                            fontSize: 15,
                            color: FladderPalette.textMuted,
                          ),
                        ),
                      ),
                    ),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.only(right: 6),
                        child: FladderAdaptiveSpinner(radius: 8),
                      ),
                    if (query.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          AppleHig.selectionHaptic();
                          _controller.clear();
                          _onQueryChanged('');
                        },
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: Color(0xFF71717A),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(LucideIcons.x, size: 13, color: FladderPalette.surface1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  FladderPillChip(
                    label: 'All',
                    selected: _scope == _SearchScope.all,
                    onTap: () => setState(() => _scope = _SearchScope.all),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  const SizedBox(width: 8),
                  FladderPillChip(
                    label: query.isNotEmpty ? 'In Library (${_libraryResults.length})' : 'In Library',
                    selected: _scope == _SearchScope.library,
                    onTap: () => setState(() => _scope = _SearchScope.library),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  ),
                  if (seerrConfigured) ...[
                    const SizedBox(width: 8),
                    FladderPillChip(
                      label: query.isNotEmpty ? 'Request via Seerr (${deduplicatedSeerr.length})' : 'Request via Seerr',
                      selected: _scope == _SearchScope.seerr,
                      onTap: () => setState(() => _scope = _SearchScope.seerr),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          if (query.isEmpty) ...[
            if (showLibrary && recentLibrary.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('Top Picks in Your Library', style: AppleHig.sectionHeaderStyle(context)),
                ),
              ),
              SliverList.separated(
                itemCount: recentLibrary.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _LibrarySearchRow(
                  item: recentLibrary[index],
                  matchedSeerr: null,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 22)),
            ],
            if (showSeerr && trendingSeerr.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('Trending to Request on Seerr', style: AppleHig.sectionHeaderStyle(context)),
                ),
              ),
              SliverList.separated(
                itemCount: trendingSeerr.take(12).length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _SeerrSearchRow(
                  poster: trendingSeerr[index],
                  downloadPercent: _downloadPercent(trendingSeerr[index]),
                  onMutated: () {},
                ),
              ),
            ],
          ] else ...[
            if (showLibrary && _libraryResults.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('In Your Library', style: AppleHig.sectionHeaderStyle(context)),
                ),
              ),
              SliverList.separated(
                itemCount: _libraryResults.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final item = _libraryResults[index];
                  final matched = item.tmdbId != null ? seerrByTmdb[item.tmdbId!] : null;
                  return _LibrarySearchRow(item: item, matchedSeerr: matched);
                },
              ),
              if (showSeerr && deduplicatedSeerr.isNotEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                    child: Divider(height: 1, color: FladderPalette.borderHairline),
                  ),
                ),
            ],
            if (showSeerr && deduplicatedSeerr.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text('Discover & Request on Seerr', style: AppleHig.sectionHeaderStyle(context)),
                ),
              ),
              SliverList.separated(
                itemCount: deduplicatedSeerr.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final poster = deduplicatedSeerr[index];
                  return _SeerrSearchRow(
                    poster: poster,
                    downloadPercent: _downloadPercent(poster),
                    onMutated: () => _runSearch(query),
                  );
                },
              ),
            ],
            if (!_loading &&
                (!showLibrary || _libraryResults.isEmpty) &&
                (!showSeerr || deduplicatedSeerr.isEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 56),
                  child: Column(
                    children: [
                      const Icon(LucideIcons.search, size: 36, color: FladderPalette.textMuted),
                      const SizedBox(height: 12),
                      Text(
                        'No results for "$query"',
                        textAlign: TextAlign.center,
                        style: AppleHig.titleStyle(context, size: 17, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Try a different title, actor, or keyword.',
                        textAlign: TextAlign.center,
                        style: AppleHig.metaStyle(),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          SliverToBoxAdapter(child: SizedBox(height: bottomInset + 108)),
        ],
      ),
    );
  }
}

class _LibrarySearchRow extends ConsumerWidget {
  final ItemBaseModel item;
  final SeerrDashboardPosterModel? matchedSeerr;

  const _LibrarySearchRow({
    required this.item,
    required this.matchedSeerr,
  });

  String _metaLine() {
    final parts = <String>[];
    final year = item.overview.productionYear ?? item.overview.yearAired;
    if (year != null) parts.add('$year');
    final rating = item.overview.parentalRating;
    if (rating != null && rating.isNotEmpty) parts.add(rating);
    if (item is SeriesModel) {
      final count = item.childCount;
      if (count != null && count > 0) parts.add('$count ${count == 1 ? 'Season' : 'Seasons'}');
    } else if (item is MovieModel && item.overview.runTime != null) {
      final mins = item.overview.runTime!.inMinutes;
      if (mins > 0) parts.add('${mins}m');
    }
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ImageData? thumb = item.images?.backDrop?.firstOrNull ?? item.bannerImage ?? item.getPosters?.primary;
    final bool isPartialOnSeerr = matchedSeerr?.mediaStatus == SeerrMediaStatus.partiallyAvailable;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            AppleHig.selectionHaptic();
            item.navigateTo(context);
          },
          child: Row(
            children: [
              Container(
                width: 116,
                height: 66,
                decoration: BoxDecoration(
                  color: FladderPalette.surface1,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: FladderImage(image: thumb, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: FladderPalette.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _metaLine(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(size: 12.5),
                    ),
                    if (isPartialOnSeerr) ...[
                      const SizedBox(height: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: FladderPalette.surface3,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: FladderPalette.borderHairline),
                        ),
                        child: const Text(
                          'More seasons on Seerr',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFE4E4E7),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FladderCircularIconButton(
                icon: LucideIcons.play,
                tooltip: 'Play ${item.name}',
                visualSize: 34,
                iconSize: 14,
                backgroundColor: Colors.transparent,
                borderColor: FladderPalette.borderStrong,
                onTap: () => item.play(context, ref),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SeerrSearchRow extends ConsumerWidget {
  final SeerrDashboardPosterModel poster;
  final double? downloadPercent;
  final VoidCallback onMutated;

  const _SeerrSearchRow({
    required this.poster,
    required this.downloadPercent,
    required this.onMutated,
  });

  String _metaLine() {
    final parts = <String>[
      poster.type == SeerrMediaType.tvshow ? 'Series' : 'Movie',
      if (poster.releaseYear != null && poster.releaseYear!.isNotEmpty) poster.releaseYear!,
    ];
    if (downloadPercent != null) {
      parts.add('Downloading ${downloadPercent!.round()}%');
    } else {
      switch (poster.mediaStatus) {
        case SeerrMediaStatus.available:
          parts.add('Available');
        case SeerrMediaStatus.partiallyAvailable:
          parts.add('Partially Available');
        case SeerrMediaStatus.processing:
          parts.add('Downloading');
        case SeerrMediaStatus.pending:
          parts.add('Pending');
        default:
          parts.add('Not in library');
      }
    }
    return parts.join(' • ');
  }

  void _openDetails(BuildContext context) {
    final localModel = poster.itemBaseModel;
    if (poster.jellyfinItemId != null &&
        poster.mediaStatus == SeerrMediaStatus.available &&
        localModel != null) {
      localModel.navigateTo(context);
      return;
    }
    context.router.push(
      SeerrDetailsRoute(
        mediaType: poster.type.name,
        tmdbId: poster.tmdbId,
        poster: poster,
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ImageData? thumb = poster.images.backDrop?.firstOrNull ?? poster.images.primary;
    final bool hasJellyfin =
        poster.jellyfinItemId != null && poster.mediaStatus == SeerrMediaStatus.available && poster.itemBaseModel != null;

    Widget trailing;
    if (hasJellyfin) {
      trailing = FladderCircularIconButton(
        icon: LucideIcons.play,
        tooltip: 'Open ${poster.title}',
        visualSize: 34,
        iconSize: 14,
        borderColor: FladderPalette.borderStrong,
        onTap: () => _openDetails(context),
      );
    } else if (downloadPercent != null) {
      trailing = _ActionStatusPill(
        label: '${downloadPercent!.round()}% ↓',
        bright: true,
        onTap: () => _openDetails(context),
      );
    } else if (poster.mediaStatus == SeerrMediaStatus.pending || poster.mediaStatus == SeerrMediaStatus.processing) {
      trailing = _ActionStatusPill(
        label: poster.mediaStatus == SeerrMediaStatus.pending ? 'Pending' : 'Processing',
        bright: false,
        onTap: () => _openDetails(context),
      );
    } else {
      trailing = _ActionStatusPill(
        label: '+ Request',
        bright: true,
        onTap: () async {
          AppleHig.lightHaptic();
          await openSeerrRequestPopup(context, poster);
          onMutated();
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            AppleHig.selectionHaptic();
            _openDetails(context);
          },
          child: Row(
            children: [
              Container(
                width: 116,
                height: 66,
                decoration: BoxDecoration(
                  color: FladderPalette.surface1,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: FladderImage(image: thumb, fit: BoxFit.cover),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      poster.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: FladderPalette.textPrimary,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _metaLine(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(size: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionStatusPill extends StatelessWidget {
  final String label;
  final bool bright;
  final VoidCallback onTap;

  const _ActionStatusPill({
    required this.label,
    required this.bright,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        AppleHig.lightHaptic();
        onTap();
      },
      child: Container(
        constraints: const BoxConstraints(minWidth: 74, minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: FladderPalette.surface3,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: bright ? FladderPalette.borderSubtle : FladderPalette.borderHairline,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: bright ? FladderPalette.textPrimary : FladderPalette.textSecondary,
            fontFeatures: AppleHig.tabularNumbers,
          ),
        ),
      ),
    );
  }
}
