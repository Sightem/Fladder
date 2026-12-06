import 'dart:async';
import 'dart:collection';

import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/api_result.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/localization_helper.dart';

class FladderSnack {
  static final FladderSnack _instance = FladderSnack._internal();
  factory FladderSnack() => _instance;
  FladderSnack._internal();

  static BuildContext? _storedContext;
  static final Queue<void Function()> _pendingNotifications = Queue();

  static void setContext(BuildContext context) {
    _storedContext = context;
    if (!context.mounted || Overlay.maybeOf(context) == null) {
      return;
    }
    final pending = List<void Function()>.from(_pendingNotifications);
    _pendingNotifications.clear();
    for (final callback in pending) {
      callback();
    }
  }

  final Queue<_NotificationEntry> _notifications = Queue();
  int _nextId = 0;

  int _getIndexById(int id) {
    var index = 0;
    for (final entry in _notifications) {
      if (entry.id == id) return index;
      index++;
    }
    return 0;
  }

  int get _notificationCount => _notifications.length;

  static void show(
    String message, {
    BuildContext? context,
    Duration? duration,
    bool permanent = false,
    String? actionLabel,
    VoidCallback? onActionPressed,
    bool showCloseButton = false,
  }) {
    final effectiveContext = context ?? _storedContext;
    if (effectiveContext == null || !effectiveContext.mounted) {
      debugPrint('FladderNotificationManager: No valid context available');
      return;
    }

    final overlay = Overlay.maybeOf(effectiveContext);
    if (overlay == null) {
      _pendingNotifications.add(
        () => show(
          message,
          duration: duration,
          permanent: permanent,
          actionLabel: actionLabel,
          onActionPressed: onActionPressed,
          showCloseButton: showCloseButton,
        ),
      );
      return;
    }
    final instance = FladderSnack();
    final id = instance._nextId++;

    final effectiveDuration = duration ?? const Duration(seconds: 5);

    late OverlayEntry overlayEntry;
    Timer? timer;
    bool removed = false;
    final widgetKey = GlobalKey<_NotificationOverlayWidgetState>();

    void finalizeRemoval() {
      timer?.cancel();
      if (overlayEntry.mounted) {
        overlayEntry.remove();
      }
      overlayEntry.dispose();
      instance._notifications.removeWhere((entry) => entry.id == id);
      instance._updatePositions();
    }

    void removeImmediately() {
      if (removed) return;
      removed = true;
      finalizeRemoval();
    }

    Future<void> removeNotification() async {
      if (removed) return;
      removed = true;
      timer?.cancel();
      final state = widgetKey.currentState;
      if (state != null && state.mounted) {
        await state.dismiss();
      }
      finalizeRemoval();
    }

    overlayEntry = OverlayEntry(
      builder: (context) => _NotificationOverlayWidget(
        key: widgetKey,
        id: id,
        message: message,
        onDismiss: removeNotification,
        onSwipedDismiss: removeImmediately,
        actionLabel: actionLabel,
        onActionPressed: onActionPressed,
        showCloseButton: showCloseButton,
      ),
    );

    final entry = _NotificationEntry(
      id: id,
      overlayEntry: overlayEntry,
      onClear: () {
        if (removed) return;
        removed = true;
        timer?.cancel();
        if (overlayEntry.mounted) {
          overlayEntry.remove();
        }
        overlayEntry.dispose();
      },
      timer: timer,
    );

    instance._notifications.add(entry);
    overlay.insert(overlayEntry);

    if (!permanent) {
      timer = Timer(effectiveDuration, removeNotification);
      entry.timer = timer;
    }
  }

  static void showException(
    Object exception, {
    StackTrace? stackTrace,
    BuildContext? context,
    Duration? duration,
    bool permanent = false,
    String? actionLabel,
    VoidCallback? onActionPressed,
    bool showCloseButton = false,
  }) {
    if (stackTrace != null) {
      debugPrint(stackTrace.toString());
    }

    show(
      exception.toString(),
      context: context,
      duration: duration,
      permanent: permanent,
      actionLabel: actionLabel,
      onActionPressed: onActionPressed,
      showCloseButton: showCloseButton,
    );
  }

  static Future<ApiResult<T>> showResponse<T>(
    Future<ApiResult<T>?> future, {
    String? successTitle,
    String Function(String error)? errorTitle,
  }) async {
    try {
      final result = await future;
      if (result == null) {
        return ApiResult.failure(ApiError(message: "No result returned"));
      }
      if (result.isSuccess) {
        if (successTitle != null) {
          show(successTitle);
        }
      } else {
        final err = result.errorMessage;
        throw Exception(err);
      }
      return result;
    } catch (e) {
      show(errorTitle != null ? errorTitle(e.toString()) : "An error occurred: $e");
      rethrow;
    }
  }

  void clearAll() {
    for (final entry in _notifications) {
      entry.onClear();
    }
    _notifications.clear();
  }

  void _updatePositions() {
    for (var i = 0; i < _notifications.length; i++) {
      final entry = _notifications.elementAt(i);
      if (entry.overlayEntry.mounted) {
        entry.overlayEntry.markNeedsBuild();
      }
    }
  }
}

class _NotificationEntry {
  final int id;
  final OverlayEntry overlayEntry;
  final VoidCallback onClear;
  Timer? timer;

  _NotificationEntry({
    required this.id,
    required this.overlayEntry,
    required this.onClear,
    this.timer,
  });
}

class _NotificationOverlayWidget extends StatefulWidget {
  final int id;
  final String message;
  final VoidCallback onDismiss;
  final VoidCallback onSwipedDismiss;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final bool showCloseButton;

  const _NotificationOverlayWidget({
    super.key,
    required this.id,
    required this.message,
    required this.onDismiss,
    required this.onSwipedDismiss,
    this.actionLabel,
    this.onActionPressed,
    this.showCloseButton = false,
  });

  @override
  State<_NotificationOverlayWidget> createState() => _NotificationOverlayWidgetState();
}

class _NotificationOverlayWidgetState extends State<_NotificationOverlayWidget> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: Curves.easeOut,
      ),
    );

    _animationController.forward();
  }

  Future<void> dismiss() async {
    if (!mounted) return;
    await _animationController.reverse();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewSize = AdaptiveLayout.viewSizeOf(context);
    final isPhone = AppleHig.isPhoneLayout(context);
    final inputDevice = AdaptiveLayout.inputDeviceOf(context);
    final screenSize = MediaQuery.of(context).size;

    final positioning = _getPositioning(isPhone ? ViewSize.phone : viewSize, screenSize);

    _slideAnimation = Tween<Offset>(
      begin: positioning.slideOffset,
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    ));

    final manager = FladderSnack();
    final currentIndex = manager._getIndexById(widget.id);
    final totalNotifications = manager._notificationCount;
    final verticalOffset = (totalNotifications - 1 - currentIndex) * 30.0;

    return Positioned(
      top: positioning.top != null ? positioning.top! + verticalOffset : null,
      left: positioning.left,
      right: positioning.right,
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: Padding(
            padding: positioning.padding,
            child: Align(
              alignment: positioning.alignment,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: positioning.maxWidth ?? double.infinity,
                ),
                child: _NotificationCard(
                  notificationId: widget.id,
                  message: widget.message,
                  onDismiss: widget.onDismiss,
                  onSwipedDismiss: widget.onSwipedDismiss,
                  actionLabel: widget.actionLabel,
                  onActionPressed: widget.onActionPressed != null
                      ? () {
                          if (inputDevice == InputDevice.dPad) {
                            _showActionDialog(context);
                          } else {
                            widget.onActionPressed?.call();
                          }
                        }
                      : null,
                  showCloseButton: widget.showCloseButton,
                  showActionInline: inputDevice != InputDevice.dPad,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showActionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(widget.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.localized.cancel),
          ),
          FilledButton(
            autofocus: true,
            onPressed: () {
              Navigator.of(dialogContext).pop();
              widget.onActionPressed?.call();
              widget.onDismiss();
            },
            child: Text(widget.actionLabel ?? context.localized.ok),
          ),
        ],
      ),
    );
  }

  _NotificationPositioning _getPositioning(ViewSize viewSize, Size screenSize) {
    switch (viewSize) {
      case ViewSize.phone:
        return _NotificationPositioning(
          top: 0,
          left: 0,
          right: 0,
          alignment: Alignment.center,
          slideOffset: const Offset(0, -1),
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top,
          ),
        );

      case ViewSize.tablet:
      case ViewSize.desktop:
        return _NotificationPositioning(
          top: 20,
          right: 20,
          alignment: Alignment.centerRight,
          maxWidth: screenSize.width / 2.5,
          slideOffset: const Offset(1, 0),
          padding: EdgeInsets.zero,
        );

      case ViewSize.television:
        return _NotificationPositioning(
          top: 40,
          right: screenSize.width / 3,
          alignment: Alignment.center,
          maxWidth: screenSize.width / 2,
          slideOffset: const Offset(0, -1),
          padding: EdgeInsets.zero,
        );
    }
  }
}

class _NotificationPositioning {
  final double? top;
  final double? left;
  final double? right;
  final double? maxWidth;
  final Offset slideOffset;
  final EdgeInsets padding;
  final Alignment alignment;

  _NotificationPositioning({
    this.top,
    this.left,
    this.right,
    this.maxWidth,
    required this.slideOffset,
    required this.padding,
    required this.alignment,
  });
}

class _NotificationCard extends StatelessWidget {
  final int notificationId;
  final String message;
  final VoidCallback onDismiss;
  final VoidCallback onSwipedDismiss;
  final String? actionLabel;
  final VoidCallback? onActionPressed;
  final bool showCloseButton;
  final bool showActionInline;

  const _NotificationCard({
    required this.notificationId,
    required this.message,
    required this.onDismiss,
    required this.onSwipedDismiss,
    this.actionLabel,
    this.onActionPressed,
    this.showCloseButton = false,
    this.showActionInline = true,
  });

  @override
  Widget build(BuildContext context) {
    final hasAction = actionLabel != null && onActionPressed != null;
    final isPhone = AppleHig.isPhoneLayout(context);

    final dismissDirection = isPhone ? DismissDirection.vertical : DismissDirection.horizontal;

    final radius = FladderTheme.defaultShape.borderRadius;

    final colorScheme = Theme.of(context).colorScheme;
    final backgroundColor = colorScheme.surfaceContainerHigh;
    final foregroundColor = colorScheme.onSurface;

    return Dismissible(
      key: ValueKey(notificationId),
      direction: dismissDirection,
      onDismissed: (_) => onSwipedDismiss(),
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: radius,
          border: Border.all(color: colorScheme.outlineVariant, width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withAlpha(110),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            mainAxisSize: isPhone ? MainAxisSize.max : MainAxisSize.min,
            spacing: 12,
            children: [
              if (isPhone)
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: foregroundColor,
                        ),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: foregroundColor,
                        ),
                  ),
                ),
              if (hasAction)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.primary,
                    foregroundColor: colorScheme.onPrimary,
                  ),
                  onPressed: () {
                    onActionPressed!();
                    if (showActionInline) {
                      onDismiss();
                    }
                  },
                  child: Text(actionLabel!),
                ),
              if (showCloseButton && !hasAction)
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: onDismiss,
                  color: foregroundColor,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NotificationManagerInitializer extends StatelessWidget {
  final Widget child;

  const NotificationManagerInitializer({
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) {
        FladderSnack.setContext(context);
      }
    });

    return child;
  }
}
