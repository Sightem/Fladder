import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/localization_delegates.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/video_player/components/video_player_next_wrapper.dart';
import 'package:fladder/screens/video_player/video_player_controls.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/poster_defaults.dart';

void main() {
  testWidgets('hidden player controls receive center and edge taps and can be unlocked', (tester) async {
    const videoKey = Key('video');
    await tester.pumpWidget(ProviderScope(
      overrides: [
        videoPlayerProvider.overrideWith(VideoPlayerNotifier.new),
        pipStateProvider.overrideWith((ref) => Stream.value(false)),
        offlineStateProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp(
        localizationsDelegates: FladderLocalizations.localizationsDelegates,
        home: Scaffold(
          body: AdaptiveLayout(
            data: const AdaptiveLayoutModel(
              viewSize: ViewSize.phone,
              layoutMode: LayoutMode.single,
              inputDevice: InputDevice.touch,
              platform: TargetPlatform.iOS,
              isDesktop: false,
              posterDefaults: PosterDefaults(size: 100, ratio: 1),
              controller: {},
              sideBarWidth: 0,
              topBarHeight: 0,
              statusBarHeight: 0,
            ),
            child: VideoPlayerNextWrapper(
              video: const ColoredBox(key: videoKey, color: Colors.black, child: SizedBox.expand()),
              controlsBuilder: (nextUpVisible) => DesktopControls(nextUpVisible: nextUpVisible),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final video = tester.getRect(find.byKey(videoKey));
    expect(tester.getRect(find.byType(DesktopControls)), video);
    final lock = find.byTooltip('Lock controls').hitTestable();
    for (final x in [0.5, 0.05, 0.95]) {
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(lock, findsNothing);
      await tester.tapAt(Offset(video.left + video.width * x, video.center.dy));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(lock, findsOneWidget);
    }
    await tester.tap(lock);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tester.tapAt(video.center);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tap to unlock').hitTestable());
    await tester.pumpAndSettle();
    expect(lock, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
