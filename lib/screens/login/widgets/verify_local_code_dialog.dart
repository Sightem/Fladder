import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/account_model.dart';
import 'package:fladder/screens/shared/passcode_input.dart';
import 'package:fladder/services/local_pin_hasher.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/localization_helper.dart';

const int _minPatternLength = 4;

/// Prompts for [user]'s local PIN/pattern and verifies it against [user.localPin]
/// (supporting salted SHA-256 hashes and transparently upgrading legacy plaintext
/// PINs via [onMigrated]).
Future<bool> verifyLocalCodeHashed(
  BuildContext context,
  AccountModel user, {
  Future<void> Function(AccountModel upgradedUser)? onMigrated,
}) async {
  final pattern = user.authMethod == Authentication.pattern;
  final matchedCode = AdaptiveLayout.viewSizeOf(context) == ViewSize.phone
      ? await showModalBottomSheet<String>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          enableDrag: !pattern,
          builder: (context) => _VerifyLocalCodeDialog(
            pattern: pattern,
            storedCode: user.localPin,
            sheet: true,
          ),
        )
      : await showDialog<String>(
          context: context,
          builder: (context) => _VerifyLocalCodeDialog(
            pattern: pattern,
            storedCode: user.localPin,
          ),
        );

  if (matchedCode == null) return false;

  if (LocalPinHasher.needsMigration(user.localPin) && onMigrated != null) {
    final upgraded = user.copyWith(localPin: LocalPinHasher.hash(matchedCode));
    await onMigrated(upgraded);
  }
  return true;
}

class _VerifyLocalCodeDialog extends StatefulWidget {
  final bool pattern;
  final String storedCode;
  final bool sheet;

  const _VerifyLocalCodeDialog({
    required this.pattern,
    required this.storedCode,
    this.sheet = false,
  });

  @override
  State<_VerifyLocalCodeDialog> createState() => _VerifyLocalCodeDialogState();
}

class _VerifyLocalCodeDialogState extends State<_VerifyLocalCodeDialog> with SingleTickerProviderStateMixin {
  late final AnimationController shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  String? error;
  bool busy = false;
  int attempt = 0;

  @override
  void dispose() {
    shake.dispose();
    super.dispose();
  }

  Future<void> _onCompleted(String code) async {
    if (busy) return;
    final l = context.localized;
    if (widget.pattern && code.length < _minPatternLength) {
      return _reject(l.patternTooShort);
    }
    if (LocalPinHasher.verify(code, widget.storedCode)) {
      busy = true;
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(code);
      return;
    }
    await _reject(widget.pattern ? l.incorrectPatternTryAgain : l.incorrectPinTryAgain);
  }

  Future<void> _reject(String message) async {
    HapticFeedback.heavyImpact();
    setState(() {
      busy = true;
      error = message;
    });
    await shake.forward(from: 0);
    if (!mounted) return;
    setState(() {
      busy = false;
      attempt++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.localized;
    final theme = Theme.of(context);
    final title = widget.pattern ? l.drawPattern : l.enterPin;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: SingleChildScrollView(
        physics: widget.pattern ? const NeverScrollableScrollPhysics() : null,
        padding: widget.sheet ? const EdgeInsets.fromLTRB(24, 0, 24, 24) : const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text(title, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
            AnimatedBuilder(
              animation: shake,
              builder: (context, child) => Transform.translate(
                offset: Offset(math.sin(shake.value * math.pi * 6) * 12 * (1 - shake.value), 0),
                child: child,
              ),
              child: widget.pattern
                  ? PatternInput(key: ValueKey(attempt), error: busy, onCompleted: _onCompleted)
                  : PinInput(key: ValueKey(attempt), error: busy, onCompleted: _onCompleted),
            ),
            Text(
              error ?? '',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error),
            ),
          ],
        ),
      ),
    );
    return widget.sheet ? Center(heightFactor: 1, child: content) : Dialog(child: content);
  }
}
