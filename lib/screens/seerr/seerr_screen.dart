import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/seerr_dashboard_provider.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/seerr/widgets/seerr_issues_sheet.dart';
import 'package:fladder/screens/seerr/widgets/seerr_poster_row.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_banner_row.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_popup.dart';
import 'package:fladder/screens/seerr/widgets/seerr_requests_sheet.dart';
import 'package:fladder/screens/settings/widgets/seerr_connection_dialog.dart';
import 'package:fladder/screens/shared/nested_scaffold.dart';
import 'package:fladder/screens/shared/nested_sliver_appbar.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/sliver_list_padding.dart';
import 'package:fladder/widgets/navigation_scaffold/components/background_image.dart';
import 'package:fladder/widgets/shared/pull_to_refresh.dart';

@RoutePage()
class SeerrScreen extends ConsumerStatefulWidget {
  const SeerrScreen({super.key});

  @override
  ConsumerState<SeerrScreen> createState() => _SeerrScreenState();
}

class _SeerrScreenState extends ConsumerState<SeerrScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refreshAll();
    });
  }

  Future<void> _refreshAll() async {
    await Future.wait([
      ref.read(seerrDashboardProvider.notifier).fetchDashboard(),
      ref.read(seerrDashboardSummaryProvider.notifier).refresh(),
    ]);
  }

  Future<void> openRequest(BuildContext context, SeerrDashboardPosterModel poster) async {
    await openSeerrRequestPopup(context, poster);
    if (!mounted) return;
    await _refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    final padding = AdaptiveLayout.adaptivePadding(context);
    final dashboardState = ref.watch(seerrDashboardProvider);
    final summaryState = ref.watch(seerrDashboardSummaryProvider);
    final seerrUser = ref.watch(seerrUserProvider);
    final canViewRecent = seerrUser?.canViewRecent ?? false;
    final canViewIssues = seerrUser == null ||
        seerrUser.hasPermission(SeerrPermission.viewIssues) ||
        seerrUser.hasPermission(SeerrPermission.manageIssues) ||
        seerrUser.hasPermission(SeerrPermission.createIssues);
    final openIssuesCount = summaryState.issueCount?.open ?? 0;
    final pendingRequestsCount = summaryState.requestCount?.pending ?? 0;
    final backgroundImages = [
      ...dashboardState.recentlyAdded,
      ...dashboardState.recentRequests,
      ...summaryState.watchlist,
      ...dashboardState.trending,
      ...dashboardState.popularMovies,
      ...dashboardState.popularSeries,
      ...dashboardState.expectedMovies,
      ...dashboardState.expectedSeries,
    ].map((e) => e.images).toList(growable: false);

    return MediaQuery.removeViewInsets(
      context: context,
      child: NestedScaffold(
        background: BackgroundImage(
          images: backgroundImages,
        ),
        body: PullToRefresh(
          refreshOnStart: false,
          onRefresh: _refreshAll,
          child: (context) => CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            controller: AdaptiveLayout.scrollOf(context, HomeTabs.seerr),
            slivers: [
              if (AppleHig.isPhoneLayout(context))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      20 + MediaQuery.paddingOf(context).left,
                      MediaQuery.paddingOf(context).top + 10,
                      20 + MediaQuery.paddingOf(context).right,
                      10,
                    ),
                    child: Text(
                      context.localized.discover,
                      style: AppleHig.titleStyle(context, size: 22).copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                )
              else if (AdaptiveLayout.viewSizeOf(context) == ViewSize.phone)
                NestedSliverAppBar(parent: context)
              else
                const DefaultSliverTopBadding(),
              SliverToBoxAdapter(
                child: Padding(
                  padding: padding.copyWith(top: 4, bottom: 12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        ActionChip(
                          avatar: const Icon(IconsaxPlusLinear.search_normal, size: 18),
                          label: Text(context.localized.search),
                          onPressed: () => context.pushRoute(SeerrSearchRoute(mode: SeerrSearchMode.search)),
                        ),
                        ActionChip(
                          avatar: const Icon(IconsaxPlusLinear.clock, size: 18),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              const Text('Requests'),
                              if (pendingRequestsCount > 0)
                                Badge(
                                  label: Text(pendingRequestsCount.toString()),
                                ),
                            ],
                          ),
                          onPressed: () async {
                            final mutated = await showSeerrRequestsDashboardSheet(
                              context: context,
                              initialTab: SeerrRequestFilterTab.all,
                            );
                            if (mutated && mounted) {
                              await _refreshAll();
                            }
                          },
                        ),
                        ActionChip(
                          avatar: const Icon(IconsaxPlusLinear.user, size: 18),
                          label: const Text('My Requests'),
                          onPressed: () async {
                            final mutated = await showSeerrRequestsDashboardSheet(
                              context: context,
                              initialTab: SeerrRequestFilterTab.mine,
                            );
                            if (mutated && mounted) {
                              await _refreshAll();
                            }
                          },
                        ),
                        if (canViewIssues)
                          ActionChip(
                            avatar: const Icon(IconsaxPlusLinear.warning_2, size: 18),
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                const Text('Issues'),
                                if (openIssuesCount > 0)
                                  Badge(
                                    label: Text(openIssuesCount.toString()),
                                  ),
                              ],
                            ),
                            onPressed: () async {
                              await showSeerrIssuesSheet(context: context);
                              if (mounted) {
                                await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
                              }
                            },
                          ),
                        ActionChip(
                          avatar: const Icon(IconsaxPlusLinear.setting_2, size: 18),
                          label: Text(seerrUser?.label ?? context.localized.seerr),
                          onPressed: () async {
                            await showSeerrConnectionDialog(context);
                            if (mounted) {
                              await _refreshAll();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (canViewRecent && dashboardState.recentlyAdded.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.recentlyAdded,
                    posters: dashboardState.recentlyAdded,
                    contentPadding: padding,
                  ),
                ),
              if (dashboardState.recentRequests.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrRequestBannerRow(
                    label: context.localized.recentRequests,
                    posters: dashboardState.recentRequests,
                    contentPadding: padding,
                    onRequestAddTap: (poster) => openRequest(context, poster),
                  ),
                ),
              if (summaryState.watchlist.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: 'Watchlist',
                    posters: summaryState.watchlist,
                    contentPadding: padding,
                  ),
                ),
              if (dashboardState.trending.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.trending,
                    posters: dashboardState.trending,
                    contentPadding: padding,
                    onLabelClick: () => context.pushRoute(SeerrSearchRoute(mode: SeerrSearchMode.trending)),
                  ),
                ),
              if (dashboardState.popularMovies.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.popularMovies,
                    posters: dashboardState.popularMovies,
                    contentPadding: padding,
                    onLabelClick: () => context.pushRoute(SeerrSearchRoute(mode: SeerrSearchMode.discoverMovies)),
                  ),
                ),
              if (dashboardState.popularSeries.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.popularSeries,
                    posters: dashboardState.popularSeries,
                    contentPadding: padding,
                    onLabelClick: () => context.pushRoute(SeerrSearchRoute(mode: SeerrSearchMode.discoverTv)),
                  ),
                ),
              if (dashboardState.expectedMovies.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.expectedMovies,
                    posters: dashboardState.expectedMovies,
                    contentPadding: padding,
                    onLabelClick: () => context.pushRoute(
                      SeerrSearchRoute(
                        mode: SeerrSearchMode.discoverMovies,
                        yearGte: DateTime.now().year,
                      ),
                    ),
                  ),
                ),
              if (dashboardState.expectedSeries.isNotEmpty)
                SliverToBoxAdapter(
                  child: SeerrPosterRow(
                    label: context.localized.expectedSeries,
                    posters: dashboardState.expectedSeries,
                    contentPadding: padding,
                    onLabelClick: () => context.pushRoute(
                      SeerrSearchRoute(
                        mode: SeerrSearchMode.discoverTv,
                        yearGte: DateTime.now().year,
                      ),
                    ),
                  ),
                ),
              const DefaultSliverBottomPadding(),
            ],
          ),
        ),
      ),
    );
  }
}
