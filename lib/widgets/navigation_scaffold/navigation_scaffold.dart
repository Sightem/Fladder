import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide ConnectionState;

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/providers/window_title_provider.dart';
import 'package:fladder/routes/auto_router.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/shared/animated_fade_size.dart';
import 'package:fladder/screens/shared/nested_bottom_appbar.dart';
import 'package:fladder/screens/video_player/audio_player_full_screen.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/widgets/navigation_scaffold/components/destination_model.dart';
import 'package:fladder/widgets/navigation_scaffold/components/drawer_back_gesture.dart';
import 'package:fladder/widgets/navigation_scaffold/components/drawer_peek.dart';
import 'package:fladder/widgets/navigation_scaffold/components/fladder_app_bar.dart';
import 'package:fladder/widgets/navigation_scaffold/components/floating_player_bar.dart';
import 'package:fladder/widgets/navigation_scaffold/components/navigation_body.dart';
import 'package:fladder/widgets/navigation_scaffold/components/navigation_drawer.dart';
import 'package:fladder/widgets/shared/animated_visibility.dart';
import 'package:fladder/widgets/shared/hide_on_scroll.dart';
import 'package:fladder/widgets/shared/status_banners.dart';
import 'package:fladder/widgets/shared/tab_back_gesture.dart';
import 'package:fladder/widgets/split_area/split_area.dart';

class NavigationScaffold extends ConsumerStatefulWidget {
  final String? currentRouteName;
  final Widget? nestedChild;
  final List<DestinationModel> destinations;
  final GlobalKey<NavigatorState>? nestedNavigatorKey;
  const NavigationScaffold({
    this.currentRouteName,
    this.nestedChild,
    required this.destinations,
    this.nestedNavigatorKey,
    super.key,
  });

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _NavigationScaffoldState();
}

class _NavigationScaffoldState extends ConsumerState<NavigationScaffold> {
  final GlobalKey<ScaffoldState> _key = GlobalKey();
  StackRouter? _attachedRouter;

  int get currentIndex =>
      widget.destinations.indexWhere((element) => element.route?.routeName == widget.currentRouteName);
  String get currentLocation => widget.currentRouteName ?? "Nothing";

  void _handleRouterChange() {
    _key.currentState?.closeDrawer();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((value) {
      if (!mounted) return;
      ref.read(viewsProvider.notifier).fetchViews();
      _attachedRouter = context.router;
      _attachedRouter?.addListener(_handleRouterChange);
    });
  }

  @override
  void dispose() {
    _attachedRouter?.removeListener(_handleRouterChange);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant NavigationScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentRouteName != oldWidget.currentRouteName && currentIndex != -1) {
      Future.microtask(() {
        if (mounted) {
          ref.read(windowTitleProvider.notifier).clearStack();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final views = ref.watch(viewsProvider.select((value) => value.views));
    final playerState = ref.watch(mediaPlaybackProvider.select((value) => value.state));
    final currentItem = ref.watch(playBackModel.select((value) => value?.item));
    final showPlayerBar = playerState == VideoPlayerState.minimized;
    final showAudioFullScreen = playerState == VideoPlayerState.fullScreen && currentItem is AudioModel;
    final showAudioSidePanel = showAudioFullScreen && AdaptiveLayout.layoutModeOf(context) == LayoutMode.dual;
    final showAudioOverlay = showAudioFullScreen && !showAudioSidePanel;

    final isDesktop = AdaptiveLayout.of(context).isDesktop || kIsWeb;

    final mediaQuery = MediaQuery.of(context);

    final paddingOf = mediaQuery.padding;
    final viewPaddingOf = mediaQuery.viewPadding;

    final bottomPadding = isDesktop ? 12.0 : paddingOf.bottom;
    final bottomViewPadding = isDesktop ? 12.0 : viewPaddingOf.bottom;
    final topRouteArgs = context.router.topRoute.args;
    final isLibrarySubRoute = widget.currentRouteName == LibrarySearchRoute.name &&
        topRouteArgs is LibrarySearchRouteArgs &&
        (topRouteArgs.parentId != null ||
            topRouteArgs.favourites != null ||
            (topRouteArgs.types?.isNotEmpty ?? false) ||
            (topRouteArgs.itemFilters?.isNotEmpty ?? false) ||
            (topRouteArgs.genres?.isNotEmpty ?? false) ||
            (topRouteArgs.studios?.isNotEmpty ?? false) ||
            (topRouteArgs.tags?.isNotEmpty ?? false) ||
            (topRouteArgs.years?.isNotEmpty ?? false));
    final isHomeScreen = currentIndex != -1 && !isLibrarySubRoute;

    final calculatedBottomViewPadding =
        showPlayerBar ? floatingPlayerHeight(context) + bottomViewPadding : bottomViewPadding;

    final currentTab = switch (widget.currentRouteName) {
      DashboardRoute.name => HomeTabs.dashboard,
      SeerrRoute.name => HomeTabs.seerr,
      LibraryRoute.name => HomeTabs.library,
      LibrarySearchRoute.name => HomeTabs.search,
      FavouritesRoute.name => HomeTabs.favorites,
      SyncedRoute.name => HomeTabs.sync,
      _ => HomeTabs.dashboard,
    };

    final isPhoneLayout = AppleHig.isPhoneLayout(context);

    final fullScreenChildRoute = fullScreenRoutes.contains(context.router.current.name);

    final drawer = !showAudioFullScreen && homeRoutes.any((element) => element.name == currentLocation)
        ? NestedNavigationDrawer(
            toggleExpanded: (value) => _key.currentState?.closeDrawer(),
            views: views,
            destinations: widget.destinations,
            currentLocation: currentLocation,
            currentIndex: currentIndex,
          )
        : null;

    Widget buildMainScaffold(BuildContext scaffoldContext) {
      final scaffold = Scaffold(
        key: _key,
        appBar: fullScreenChildRoute ||
                (showAudioFullScreen && AdaptiveLayout.layoutModeOf(scaffoldContext) == LayoutMode.single)
            ? null
            : FladderAppBar(
                isDesktop: isDesktop,
                label: currentIndex == -1 ? "" : null,
              ),
        extendBodyBehindAppBar: true,
        resizeToAvoidBottomInset: false,
        extendBody: true,
        floatingActionButton: !showAudioFullScreen &&
                !isPhoneLayout &&
                AdaptiveLayout.layoutModeOf(scaffoldContext) == LayoutMode.single &&
                isHomeScreen
            ? widget.destinations.elementAtOrNull(currentIndex)?.floatingActionButton?.normal
            : null,
        drawer: drawer != null ? DrawerBackGesture(child: drawer) : null,
        bottomNavigationBar: AdaptiveLayout.viewSizeOf(scaffoldContext) == ViewSize.television
            ? SizedBox(height: calculatedBottomViewPadding)
            : AnimatedVisibility(
                visible: !showAudioFullScreen && (isHomeScreen && isPhoneLayout),
                hiddenHeight: calculatedBottomViewPadding,
                duration: const Duration(milliseconds: 250),
                child: HideOnScroll(
                  controller: AdaptiveLayout.scrollOf(scaffoldContext, currentTab),
                  forceHide: !isHomeScreen,
                  child: NestedBottomAppBar(
                    child: SizedBox(
                      height: 54,
                      child: Row(
                        children: widget.destinations.map((destination) {
                          final selected = widget.currentRouteName == destination.route?.routeName;
                          final activeColor = FladderPalette.textPrimary;
                          const inactiveColor = Color(0xFF8E8E93);
                          final Widget iconWidget = (selected ? destination.selectedIcon : destination.icon) ??
                              destination.icon ??
                              const SizedBox.shrink();
                          return Expanded(
                            child: Semantics(
                              button: true,
                              selected: selected,
                              label: destination.label,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (selected) {
                                    AppleHig.selectionHaptic();
                                    final controller = AdaptiveLayout.scrollOf(scaffoldContext, currentTab);
                                    if (controller.positions.length == 1 && controller.offset > 0) {
                                      controller.animateTo(
                                        0,
                                        duration: const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                      );
                                    }
                                    return;
                                  }
                                  destination.action?.call();
                                },
                                onLongPress: destination.onLongPress,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutCubic,
                                  decoration: BoxDecoration(
                                    color: selected ? FladderPalette.glassActivePill : Colors.transparent,
                                    borderRadius: BorderRadius.circular(27),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      IconTheme(
                                        data: IconThemeData(
                                          color: selected ? activeColor : inactiveColor,
                                          size: 22,
                                        ),
                                        child: iconWidget,
                                      ),
                                      const SizedBox(height: 3),
                                      MediaQuery.withClampedTextScaling(
                                        maxScaleFactor: 1.15,
                                        child: Text(
                                          destination.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                                            color: selected ? activeColor : inactiveColor,
                                            letterSpacing: -0.1,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ),
        body: widget.nestedChild != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  NavigationBody(
                    child: TabBackGesture(
                      enabled: !showAudioOverlay && currentIndex > 0 && context.router.stackData.length < 2,
                      onBack: () {
                        if (widget.destinations.isNotEmpty) {
                          widget.destinations.first.action?.call();
                        }
                      },
                      child: widget.nestedChild!,
                    ),
                    parentContext: scaffoldContext,
                    currentIndex: currentIndex,
                    destinations: widget.destinations,
                    currentLocation: currentLocation,
                    drawerKey: _key,
                  ),
                  if (drawer != null &&
                      AdaptiveLayout.viewSizeOf(scaffoldContext) != ViewSize.phone &&
                      AdaptiveLayout.inputDeviceOf(scaffoldContext) == InputDevice.touch)
                    const DrawerEdgeBlocker(),
                ],
              )
            : null,
      );
      if (drawer == null || isPhoneLayout) return scaffold;
      return DrawerPeek(
        drawer: drawer,
        canPeek: () => _key.currentState?.isDrawerOpen == false,
        child: scaffold,
      );
    }

    final Widget audioOverlay = showAudioFullScreen
        ? const AudioPlayerFullScreen(
            key: ValueKey("audio_full_screen"),
          )
        : const SizedBox.shrink();

    return PopScope(
      canPop: !showAudioOverlay && currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (showAudioOverlay) {
          ref.read(mediaPlaybackProvider.notifier).update(
                (state) => state.copyWith(state: VideoPlayerState.minimized),
              );
          return;
        }
        if (currentIndex != 0 && widget.destinations.isNotEmpty) {
          widget.destinations.first.action?.call();
        }
      },
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: MediaQuery(
              data: mediaQuery.copyWith(
                padding: paddingOf.copyWith(
                  bottom: showPlayerBar ? floatingPlayerHeight(context) + 12 + bottomPadding : bottomPadding,
                ),
                viewPadding: viewPaddingOf.copyWith(
                  top: mediaQuery.viewPadding.top,
                  bottom: calculatedBottomViewPadding,
                ),
              ),
              child: SplitArea(
                axis: Axis.horizontal,
                areas: [
                  Area(
                    initialArea: 0.7,
                  ),
                  Area(
                    initialArea: 0.3,
                    minArea: 0.2,
                    maxArea: 0.5,
                    constraints: const BoxConstraints(minWidth: 200, maxWidth: 500),
                  ),
                ],
                children: [
                  buildMainScaffold(context),
                  if (showAudioSidePanel)
                    SizedBox(
                      width: double.infinity,
                      child: audioOverlay,
                    ),
                ],
              ),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: AnimatedFadeSize(
              child: SizedBox(
                width: double.infinity,
                child: showPlayerBar ? const FloatingPlayerBar() : const SizedBox.shrink(),
              ),
            ),
          ),
          if (showAudioOverlay)
            TabBackGesture(
              enabled: true,
              onBack: () => ref
                  .read(mediaPlaybackProvider.notifier)
                  .update((state) => state.copyWith(state: VideoPlayerState.minimized)),
              child: audioOverlay,
            ),
          if (!AdaptiveLayout.of(context).isDesktop) const Align(alignment: Alignment.topCenter, child: StatusBanners())
        ],
      ),
    );
  }
}
