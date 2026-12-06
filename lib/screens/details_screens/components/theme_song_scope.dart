import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/providers/theme_song_provider.dart';

/// Manages theme song playback for the wrapped detail page across route changes
/// and widget disposal.
class ThemeSongScope extends ConsumerStatefulWidget {
  final String itemId;
  final String? fallbackSeriesId;
  final Widget child;

  const ThemeSongScope({
    required this.itemId,
    this.fallbackSeriesId,
    required this.child,
    super.key,
  });

  @override
  ConsumerState<ThemeSongScope> createState() => _ThemeSongScopeState();
}

class _ThemeSongScopeState extends ConsumerState<ThemeSongScope> with RouteAware {
  PageRoute<dynamic>? _subscribedRoute;
  ThemeSongPlayer? _themeSongPlayer;

  void _scheduleStartIfCurrent() {
    Future.microtask(() {
      if (!mounted) return;
      final isCurrent = _subscribedRoute?.isCurrent ?? ModalRoute.of(context)?.isCurrent ?? true;
      if (!isCurrent) return;
      unawaited(
        ref.read(themeSongPlayerProvider.notifier).playForItem(
              widget.itemId,
              fallbackSeriesId: widget.fallbackSeriesId,
              owner: this,
            ),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _themeSongPlayer = ref.read(themeSongPlayerProvider.notifier);

    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && !identical(route, _subscribedRoute)) {
      if (_subscribedRoute != null) {
        themeSongRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      themeSongRouteObserver.subscribe(this, route);
    }

    _scheduleStartIfCurrent();
  }

  @override
  void didUpdateWidget(covariant ThemeSongScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemId != widget.itemId || oldWidget.fallbackSeriesId != widget.fallbackSeriesId) {
      _scheduleStartIfCurrent();
    }
  }

  @override
  void didPushNext() {
    unawaited(_themeSongPlayer?.stopForOwner(this, fadeOut: true));
  }

  @override
  void didPopNext() {
    _scheduleStartIfCurrent();
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      themeSongRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    unawaited(_themeSongPlayer?.stopForOwner(this, fadeOut: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
