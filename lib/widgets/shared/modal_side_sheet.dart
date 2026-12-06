import 'package:material_ui/material_ui.dart';

import 'package:fladder/theme.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';

Future<void> showModalSideSheet(
  BuildContext context, {
  required Widget content,
  Widget? header,
  bool barrierDismissible = true,
  bool backButton = false,
  bool closeButton = false,
  bool addDivider = true,
  List<Widget>? actions,
  Function()? onDismiss,
  Duration? transitionDuration,
}) async {
  await showGeneralDialog(
    context: context,
    transitionDuration: transitionDuration ?? const Duration(milliseconds: 200),
    barrierDismissible: barrierDismissible,
    barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.3),
    barrierLabel: 'Material 3 side sheet',
    useRootNavigator: false,
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final isRtl = Directionality.of(context) == TextDirection.rtl;
      return SlideTransition(
        position: Tween(begin: Offset(isRtl ? -1 : 1, 0), end: const Offset(0, 0)).animate(
          animation,
        ),
        child: child,
      );
    },
    pageBuilder: (context, animation1, animation2) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.all(16.0).copyWith(
            top: MediaQuery.paddingOf(context).top + AdaptiveLayout.of(context).topBarHeight,
          ),
          child: Sheet(
            header: header,
            backButton: backButton,
            closeButton: closeButton,
            actions: actions,
            content: content,
            addDivider: addDivider,
          ),
        ),
      );
    },
  );
  onDismiss?.call();
}

class Sheet extends StatelessWidget {
  final Widget? header;
  final bool backButton;
  final bool closeButton;
  final Widget content;
  final bool addDivider;
  final List<Widget>? actions;

  const Sheet({
    super.key,
    this.header,
    required this.backButton,
    required this.closeButton,
    required this.content,
    required this.addDivider,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final size = mediaQuery.size;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final resolvedPadding = mediaQuery.padding.copyWith(
      left: isRtl ? mediaQuery.padding.left : 0,
      right: isRtl ? 0 : mediaQuery.padding.right,
      top: 0,
    );
    final maxWidth = (size.width <= 600 ? size.width : 400.0).clamp(0.0, double.infinity).toDouble();
    final minWidth = maxWidth < 256.0 ? maxWidth : 256.0;

    return MediaQuery(
      data: mediaQuery.copyWith(padding: resolvedPadding),
      child: Material(
        elevation: 1,
        color: colorScheme.surface,
        surfaceTintColor: colorScheme.onSurface,
        borderRadius: FladderTheme.largeShape.borderRadius,
        child: Padding(
          padding: resolvedPadding,
          child: Container(
            constraints: BoxConstraints(
              minWidth: minWidth,
              maxWidth: maxWidth,
              minHeight: size.height,
              maxHeight: size.height,
            ),
            child: Column(
              children: [
                _buildHeader(context),
                Expanded(
                  child: content,
                ),
                if (actions?.isNotEmpty ?? false) _buildFooter(context)
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 16, 16),
      child: Row(
        children: [
          Visibility(
            visible: backButton,
            child: const BackButton(),
          ),
          if (header != null)
            Expanded(
              child: Material(
                textStyle: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                color: Colors.transparent,
                child: header!,
              ),
            )
          else
            const Spacer(),
          Visibility(
            visible: closeButton,
            child: const CloseButton(),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Column(
      children: [
        Visibility(
          visible: addDivider,
          child: const Divider(
            indent: 24,
            endIndent: 24,
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 24, 24),
          child: Row(
            children: actions ?? [],
          ),
        ),
      ],
    );
  }
}
