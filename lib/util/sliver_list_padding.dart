import 'package:material_ui/material_ui.dart';

import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';

class DefaultSliverBottomPadding extends StatelessWidget {
  const DefaultSliverBottomPadding({super.key});

  @override
  Widget build(BuildContext context) {
    return (!AppleHig.isPhoneLayout(context))
        ? SliverPadding(padding: EdgeInsets.only(bottom: 60 + MediaQuery.of(context).padding.bottom))
        : SliverPadding(padding: EdgeInsets.only(bottom: 100 + MediaQuery.of(context).padding.bottom));
  }
}

class DefaultSliverTopBadding extends StatelessWidget {
  const DefaultSliverTopBadding({super.key});

  @override
  Widget build(BuildContext context) {
    return (AppleHig.isPhoneLayout(context))
        ? const SliverToBoxAdapter()
        : SliverPadding(
            padding:
                EdgeInsets.only(top: MediaQuery.of(context).padding.top + AdaptiveLayout.of(context).statusBarHeight),
          );
  }
}
