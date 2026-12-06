import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/auth_provider.dart';
import 'package:fladder/providers/favourites_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_bookmarks_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/seerr/widgets/seerr_requests_sheet.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/user_icon.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/custom_cache_manager.dart';
import 'package:fladder/util/duration_extensions.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/item_base_model/play_item_helpers.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/seerr_helpers.dart';

/// Netflix-faithful + Apple HIG "My Fladder" user hub (`05 · My Fladder (Hub)`).
class MobileMyFladderView extends ConsumerStatefulWidget {
  const MobileMyFladderView({super.key});

  @override
  ConsumerState<MobileMyFladderView> createState() => _MobileMyFladderViewState();
}

class _MobileMyFladderViewState extends ConsumerState<MobileMyFladderView> {
  bool _openingBookmark = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(favouritesProvider.notifier).fetchFavourites();
      if (SeerrHelpers.isConfigured(ref.read(userProvider)?.seerrCredentials)) {
        ref.read(seerrDashboardSummaryProvider.notifier).refresh();
      }
    });
  }

  Future<void> _refresh() async {
    await ref.read(favouritesProvider.notifier).fetchFavourites();
    if (!mounted) return;
    if (SeerrHelpers.isConfigured(ref.read(userProvider)?.seerrCredentials)) {
      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
    }
  }

  Future<void> _openProfileSwitcher(BuildContext context) async {
    AppleHig.selectionHaptic();
    if (AppleHig.isApplePlatform(context)) {
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (popupContext) => FladderDarkScope(
          child: CupertinoActionSheet(
            title: Text(ref.read(userProvider)?.name ?? 'Profile'),
            actions: [
              CupertinoActionSheetAction(
                onPressed: () {
                  Navigator.of(popupContext).pop();
                  context.router.push(const SettingsRoute());
                },
                child: Text(context.localized.settings),
              ),
              CupertinoActionSheetAction(
                onPressed: () {
                  Navigator.of(popupContext).pop();
                  context.router.push(const LockRoute());
                },
                child: const Text('Lock Profile'),
              ),
              CupertinoActionSheetAction(
                isDestructiveAction: true,
                onPressed: () async {
                  Navigator.of(popupContext).pop();
                  await ref.read(authProvider.notifier).switchUser();
                  if (context.mounted) {
                    context.router.replaceAll([LoginRoute()]);
                  }
                },
                child: const Text('Switch Profile'),
              ),
            ],
            cancelButton: CupertinoActionSheetAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(popupContext).pop(),
              child: const Text('Cancel'),
            ),
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: FladderPalette.surface1,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => FladderDarkScope(
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FladderSheetHeader(title: ref.read(userProvider)?.name ?? 'Profile'),
              ListTile(
                leading: const Icon(LucideIcons.settings, color: FladderPalette.textPrimary),
                title: Text(context.localized.settings),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.router.push(const SettingsRoute());
                },
              ),
              ListTile(
                leading: const Icon(LucideIcons.lock, color: FladderPalette.textPrimary),
                title: const Text('Lock Profile'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.router.push(const LockRoute());
                },
              ),
              ListTile(
                leading: const Icon(LucideIcons.users, color: FladderPalette.textPrimary),
                title: const Text('Switch Profile'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await ref.read(authProvider.notifier).switchUser();
                  if (context.mounted) {
                    context.router.replaceAll([LoginRoute()]);
                  }
                },
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openBookmark(BuildContext context, String itemId, VideoBookmark bookmark) async {
    if (_openingBookmark) return;
    _openingBookmark = true;
    AppleHig.lightHaptic();
    try {
      final resp = await ref.read(jellyApiProvider).usersUserIdItemsItemIdGet(itemId: itemId);
      final model = resp.body;
      if (model == null || !context.mounted) {
        if (context.mounted) {
          FladderSnack.show('Could not load bookmarked item', context: context);
        }
        return;
      }
      await model.play(context, ref, startPosition: bookmark.position);
    } catch (_) {
      if (context.mounted) {
        FladderSnack.show('Could not start playback for bookmark', context: context);
      }
    } finally {
      _openingBookmark = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userProvider);
    final favourites = ref.watch(favouritesProvider);
    final syncState = ref.watch(syncProvider);
    final canDownload = ref.watch(showSyncButtonProviderProvider) && !kIsWeb;
    final seerrConfigured = SeerrHelpers.isConfigured(user?.seerrCredentials);
    final seerrSummary = seerrConfigured ? ref.watch(seerrDashboardSummaryProvider) : null;
    final bookmarksMap = ref.watch(videoBookmarksProvider);

    final allBookmarks = <(String, VideoBookmark)>[
      for (final entry in bookmarksMap.entries)
        for (final bm in entry.value) (entry.key, bm),
    ]..sort((a, b) => b.$2.createdAt.compareTo(a.$2.createdAt));

    final allFavItems = favourites.favourites.values.expand((list) => list).toList();
    final watchlistItems = seerrSummary?.watchlist ?? const <SeerrDashboardPosterModel>[];

    final pendingReqCount = seerrSummary?.requestCount?.pending ?? 0;
    final processingReqCount = seerrSummary?.requestCount?.processing ?? 0;
    final openIssueCount = seerrSummary?.issueCount?.open ?? 0;
    final totalSeerrBadge = pendingReqCount + processingReqCount + openIssueCount;

    final syncedCount = syncState.items.length;
    final mediaPadding = MediaQuery.paddingOf(context);
    final topInset = mediaPadding.top;
    final bottomInset = mediaPadding.bottom;
    final hLeft = 16 + mediaPadding.left;
    final hRight = 16 + mediaPadding.right;
    final controller = AdaptiveLayout.scrollOf(context, HomeTabs.favorites);
    final isApple = AppleHig.isApplePlatform(context);

    final scrollView = CustomScrollView(
      controller: controller,
      physics: AppleHig.scrollPhysics(context),
      slivers: [
        SliverToBoxAdapter(child: SizedBox(height: topInset + 8)),
        if (isApple) CupertinoSliverRefreshControl(onRefresh: _refresh),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20 + mediaPadding.left, 4, 12 + mediaPadding.right, 16),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _openProfileSwitcher(context),
                    behavior: HitTestBehavior.opaque,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: UserIcon(
                            user: user,
                            size: const Size(32, 32),
                            cornerRadius: 8,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            user?.name ?? 'My Fladder',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppleHig.titleStyle(context, size: 22),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(LucideIcons.chevronDown, size: 18, color: FladderPalette.textSecondary),
                      ],
                    ),
                  ),
                ),
                if (seerrConfigured)
                  FladderCircularIconButton(
                    icon: LucideIcons.bell,
                    tooltip: 'Seerr Requests & Issues',
                    showBadgeDot: totalSeerrBadge > 0,
                    onTap: () => showSeerrRequestsDashboardSheet(context: context),
                  ),
                FladderCircularIconButton(
                  icon: LucideIcons.menu,
                  tooltip: context.localized.settings,
                  onTap: () => context.router.push(const SettingsRoute()),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
            child: Column(
              children: [
                if (canDownload) ...[
                  _HubActionRowCard(
                    icon: LucideIcons.download,
                    title: 'Downloads & Smart Sync',
                    subtitle: syncedCount > 0
                        ? '$syncedCount ${syncedCount == 1 ? 'item' : 'items'} ready offline'
                        : 'Manage offline downloads & smart sync',
                    onTap: () => context.router.push(const SyncedRoute()),
                  ),
                  const SizedBox(height: 10),
                ],
                if (seerrConfigured)
                  _HubActionRowCard(
                    icon: LucideIcons.sparkles,
                    title: 'Seerr Requests & Issues',
                    subtitle: [
                      '$pendingReqCount Pending',
                      '$processingReqCount Downloading',
                      '$openIssueCount ${openIssueCount == 1 ? 'Issue' : 'Issues'}',
                    ].join(' • '),
                    badgeCount: totalSeerrBadge,
                    onTap: () => showSeerrRequestsDashboardSheet(context: context),
                  ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        if (allBookmarks.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 12),
              child: Text("Bookmarks You've Saved", style: AppleHig.sectionHeaderStyle(context)),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 152,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: AppleHig.scrollPhysics(context),
                padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
                itemCount: allBookmarks.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final (itemId, bm) = allBookmarks[index];
                  return _BookmarkCard(
                    bookmark: bm,
                    onTap: () => _openBookmark(context, itemId, bm),
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
        if (watchlistItems.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 10),
              child: Text('Seerr Watchlist', style: AppleHig.sectionHeaderStyle(context)),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 166,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: AppleHig.scrollPhysics(context),
                padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
                itemCount: watchlistItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final poster = watchlistItems[index];
                  return _HubPosterTile(
                    image: poster.images.primary,
                    title: poster.title,
                    showSeerrBadge: poster.mediaStatus != SeerrMediaStatus.available,
                    onTap: () {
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
                  );
                },
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
        if (allFavItems.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _MyListSectionHeader(
              title: "Shows & Movies You've Liked",
              horizontalLeft: hLeft,
              horizontalRight: hRight,
              onSeeAll: () => context.router.push(LibrarySearchRoute(favourites: true)),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 166,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: AppleHig.scrollPhysics(context),
                padding: EdgeInsets.fromLTRB(hLeft, 0, hRight, 0),
                itemCount: allFavItems.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = allFavItems[index];
                  return _HubPosterTile(
                    image: item.getPosters?.primary ?? item.bannerImage,
                    title: item.name,
                    onTap: () => item.navigateTo(context),
                  );
                },
              ),
            ),
          ),
        ],
        if (allBookmarks.isEmpty && watchlistItems.isEmpty && allFavItems.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hLeft, 24, hRight, 24),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                decoration: BoxDecoration(
                  color: FladderPalette.surface1,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                child: Column(
                  children: [
                    const Icon(LucideIcons.heart, size: 32, color: FladderPalette.textMuted),
                    const SizedBox(height: 12),
                    Text(
                      'Your list is empty',
                      textAlign: TextAlign.center,
                      style: AppleHig.titleStyle(context, size: 17, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Favorite shows, movies, or save video bookmarks to quickly jump back in here.',
                      textAlign: TextAlign.center,
                      style: AppleHig.metaStyle(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(child: SizedBox(height: bottomInset + 108)),
      ],
    );

    return FladderDarkScope(
      child: Container(
        color: FladderPalette.canvas,
        child: isApple
            ? scrollView
            : RefreshIndicator(
                onRefresh: _refresh,
                color: FladderPalette.textPrimary,
                backgroundColor: FladderPalette.surface2,
                child: scrollView,
              ),
      ),
    );
  }
}

class _HubActionRowCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final int badgeCount;
  final VoidCallback onTap;

  const _HubActionRowCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: FladderPalette.surface1,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          AppleHig.selectionHaptic();
          onTap();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: FladderPalette.borderHairline),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: FladderPalette.surface3,
                  shape: BoxShape.circle,
                  border: Border.all(color: FladderPalette.borderHairline),
                ),
                child: Icon(icon, size: 18, color: FladderPalette.textPrimary),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: FladderPalette.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(size: 12.5),
                    ),
                  ],
                ),
              ),
              if (badgeCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: FladderPalette.accent,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$badgeCount',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: FladderPalette.textPrimary,
                      fontFeatures: AppleHig.tabularNumbers,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              const Icon(LucideIcons.chevronRight, size: 18, color: FladderPalette.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookmarkCard extends StatelessWidget {
  final VideoBookmark bookmark;
  final VoidCallback onTap;

  const _BookmarkCard({
    required this.bookmark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final titleText = bookmark.label.isNotEmpty
        ? bookmark.label
        : 'Starts at ${bookmark.position.readAbleDuration}';
    final subParts = <String>[
      if (bookmark.itemTitle != null && bookmark.itemTitle!.isNotEmpty) bookmark.itemTitle!,
      if (bookmark.subtitle != null && bookmark.subtitle!.isNotEmpty) bookmark.subtitle!,
    ];

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 184,
        decoration: BoxDecoration(
          color: FladderPalette.surface1,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: FladderPalette.borderHairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bookmark.imageUrl != null && bookmark.imageUrl!.isNotEmpty)
                    if (bookmark.imageUrl!.startsWith('http://') || bookmark.imageUrl!.startsWith('https://'))
                      CachedNetworkImage(
                        imageUrl: bookmark.imageUrl!,
                        cacheManager: CustomCacheManager.instance,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) => Container(color: FladderPalette.surface2),
                      )
                    else if (!kIsWeb)
                      Image.file(
                        File(bookmark.imageUrl!),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(color: FladderPalette.surface2),
                      )
                    else
                      Container(color: FladderPalette.surface2)
                  else
                    Container(color: FladderPalette.surface2),
                  Positioned(
                    left: 8,
                    bottom: 8,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xAA000000),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xCCFFFFFF), width: 1.2),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 1.5),
                        child: Icon(LucideIcons.play, size: 12, color: FladderPalette.textPrimary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    titleText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: FladderPalette.textPrimary,
                      fontFeatures: AppleHig.tabularNumbers,
                    ),
                  ),
                  if (subParts.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppleHig.metaStyle(size: 11),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MyListSectionHeader extends StatelessWidget {
  final String title;
  final VoidCallback onSeeAll;
  final double horizontalLeft;
  final double horizontalRight;

  const _MyListSectionHeader({
    required this.title,
    required this.onSeeAll,
    this.horizontalLeft = 16,
    this.horizontalRight = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalLeft, 0, horizontalRight, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: AppleHig.sectionHeaderStyle(context)),
          ),
          GestureDetector(
            onTap: () {
              AppleHig.selectionHaptic();
              onSeeAll();
            },
            behavior: HitTestBehavior.opaque,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'See All',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: FladderPalette.textSecondary,
                  ),
                ),
                SizedBox(width: 2),
                Icon(LucideIcons.chevronRight, size: 15, color: FladderPalette.textSecondary),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HubPosterTile extends StatelessWidget {
  final ImageData? image;
  final String title;
  final bool showSeerrBadge;
  final VoidCallback onTap;

  const _HubPosterTile({
    required this.image,
    required this.title,
    this.showSeerrBadge = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        AppleHig.selectionHaptic();
        onTap();
      },
      child: Container(
        width: 112,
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
              image: image,
              fit: BoxFit.cover,
              placeHolder: Center(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppleHig.metaStyle(size: 11.5),
                  ),
                ),
              ),
            ),
            if (showSeerrBadge)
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
  }
}
