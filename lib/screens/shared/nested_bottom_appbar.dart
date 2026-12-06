import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/providers/settings/client_settings_provider.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';

class NestedBottomAppBar extends ConsumerWidget {
  final Widget child;
  const NestedBottomAppBar({required this.child, super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enableBlur = ref.watch(clientSettingsProvider.select((value) => value.enableBlurEffects));
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset > 0 ? bottomInset + 6 : 14),
      child: FladderLiquidGlass(
        borderRadius: BorderRadius.circular(31),
        enableBlur: enableBlur,
        fillColor: enableBlur ? FladderPalette.glassFill : const Color(0xF216161A),
        borderColor: FladderPalette.borderSubtle,
        padding: const EdgeInsets.all(4),
        child: child,
      ),
    );
  }
}
