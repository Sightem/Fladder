import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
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
  RouteObserver<PageRoute<dynamic>>? _subscribedObserver;
  ThemeSongPlayer? _themeSongPlayer;
  bool _hasStartedForInitialAttach = false;

  RouteObserver<PageRoute<dynamic>> _resolveObserver(BuildContext context) {
    try {
      final scoped = RouterScope.of(context).firstObserverOfType<RouteObserver<PageRoute<dynamic>>>();
      if (scoped != null) return scoped;
    } catch (_) {
      // Not inside an AutoRoute RouterScope; fall back to global observer.
    }
    return themeSongRouteObserver;
  }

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
    var shouldScheduleStart = false;

    if (route is PageRoute<dynamic>) {
      final observer = _resolveObserver(context);
      if (!identical(route, _subscribedRoute) || !identical(observer, _subscribedObserver)) {
        if (_subscribedRoute != null) {
          _subscribedObserver?.unsubscribe(this);
        }
        _subscribedRoute = route;
        _subscribedObserver = observer;
        observer.subscribe(this, route);
        shouldScheduleStart = true;
      }
    } else if (!_hasStartedForInitialAttach) {
      shouldScheduleStart = true;
    }

    if (shouldScheduleStart) {
      _hasStartedForInitialAttach = true;
      _scheduleStartIfCurrent();
    }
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
  void didPop() {
    unawaited(_themeSongPlayer?.stopForOwner(this, fadeOut: true));
  }

  @override
  void didPopNext() {
    _scheduleStartIfCurrent();
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      _subscribedObserver?.unsubscribe(this);
      _subscribedRoute = null;
      _subscribedObserver = null;
    }
    unawaited(_themeSongPlayer?.stopForOwner(this, fadeOut: true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
