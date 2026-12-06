import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide ConnectionState;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'package:fladder/providers/arguments_provider.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/widgets/full_screen_helpers/full_screen_wrapper.dart';
import 'package:fladder/widgets/shared/status_banners.dart';

class DefaultTitleBar extends ConsumerStatefulWidget {
  final String? label;
  final double? height;
  final Brightness? brightness;
  const DefaultTitleBar({this.height = defaultTitleBarHeight, this.label, this.brightness, super.key});

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _DefaultTitleBarState();
}

class _DefaultTitleBarState extends ConsumerState<DefaultTitleBar> with WindowListener {
  bool hovering = false;
  bool _isMinimized = false;
  bool _isMaximized = false;

  bool get _isDesktopPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();
    if (_isDesktopPlatform) {
      windowManager.addListener(this);
      _syncWindowState();
    }
  }

  Future<void> _syncWindowState() async {
    try {
      final isMinimized = await windowManager.isMinimized();
      final isMaximized = await windowManager.isMaximized();
      if (!mounted) return;
      setState(() {
        _isMinimized = isMinimized;
        _isMaximized = isMaximized;
      });
    } catch (_) {}
  }

  @override
  void onWindowMaximize() {
    if (mounted) {
      setState(() => _isMaximized = true);
    }
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) {
      setState(() => _isMaximized = false);
    }
  }

  @override
  void onWindowMinimize() {
    if (mounted) {
      setState(() => _isMinimized = true);
    }
  }

  @override
  void onWindowRestore() {
    if (mounted) {
      setState(() => _isMinimized = false);
    }
  }

  @override
  void dispose() {
    if (_isDesktopPlatform) {
      windowManager.removeListener(this);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(argumentsStateProvider.select((value) => value.htpcMode))) return const SizedBox.shrink();
    final platform = AdaptiveLayout.of(context).platform;
    if (platform == TargetPlatform.android || platform == TargetPlatform.iOS) return const StatusBanners();

    final theme = Theme.of(context);
    final brightness = widget.brightness ?? theme.brightness;
    final iconColor = theme.colorScheme.onSurface.withValues(alpha: 0.65);

    final surfaceColor = theme.colorScheme.surface;
    final titleBarHeight = widget.height ?? defaultTitleBarHeight;

    return ExcludeFocus(
      child: MouseRegion(
        onEnter: (event) => setState(() => hovering = true),
        onExit: (event) => setState(() => hovering = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          decoration: BoxDecoration(
              gradient: LinearGradient(
            colors: [
              surfaceColor.withValues(alpha: hovering ? 0.7 : 0),
              surfaceColor.withValues(alpha: 0),
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          )),
          height: titleBarHeight,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (!kIsWeb)
                switch (platform) {
                  TargetPlatform.android || TargetPlatform.iOS => SizedBox(height: MediaQuery.paddingOf(context).top),
                  TargetPlatform.windows || TargetPlatform.linux => Container(
                      child: Row(
                        children: [
                          Expanded(
                            child: Container(
                              color: Colors.black.withValues(alpha: 0),
                              child: DragToMoveArea(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.max,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.only(left: 16),
                                      child: DefaultTextStyle(
                                        style: TextStyle(
                                          color: iconColor,
                                          fontSize: 14,
                                        ),
                                        child: Text(widget.label ?? ""),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(boxShadow: [
                              BoxShadow(
                                color: surfaceColor.withValues(alpha: 0.5),
                                blurRadius: 32,
                                spreadRadius: 10,
                                offset: const Offset(8, -6),
                              ),
                            ]),
                            child: Row(
                              children: [
                                IconButton(
                                  style: IconButton.styleFrom(
                                      hoverColor: brightness == Brightness.light
                                          ? Colors.black.withValues(alpha: 0.1)
                                          : Colors.white.withValues(alpha: 0.2),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2))),
                                  onPressed: () async {
                                    fullScreenHelper.closeFullScreen(ref);
                                    if (_isMinimized) {
                                      await windowManager.restore();
                                    } else {
                                      await windowManager.minimize();
                                    }
                                  },
                                  icon: Transform.translate(
                                    offset: const Offset(0, -2),
                                    child: Icon(
                                      Icons.minimize_rounded,
                                      color: iconColor,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  style: IconButton.styleFrom(
                                    hoverColor: brightness == Brightness.light
                                        ? Colors.black.withValues(alpha: 0.1)
                                        : Colors.white.withValues(alpha: 0.2),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
                                  ),
                                  onPressed: () async {
                                    fullScreenHelper.closeFullScreen(ref);
                                    if (_isMaximized) {
                                      await windowManager.unmaximize();
                                    } else {
                                      await windowManager.maximize();
                                    }
                                  },
                                  icon: Transform.translate(
                                    offset: const Offset(0, 0),
                                    child: Icon(
                                      _isMaximized ? Icons.maximize_rounded : Icons.crop_square_rounded,
                                      color: iconColor,
                                      size: 19,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  style: IconButton.styleFrom(
                                    hoverColor: Colors.red,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  onPressed: () async {
                                    windowManager.close();
                                  },
                                  icon: Transform.translate(
                                    offset: const Offset(0, -2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      color: iconColor,
                                      size: 23,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  TargetPlatform.macOS => const SizedBox.shrink(),
                  _ => Text(widget.label ?? "Fladder"),
                },
              const StatusBanners()
            ],
          ),
        ),
      ),
    );
  }
}
