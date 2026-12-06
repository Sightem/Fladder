import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/shared/user_icon.dart';
import 'package:fladder/screens/video_player/components/video_player_next_wrapper.dart';
import 'package:fladder/screens/video_player/video_player_controls.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/bitrate_helper.dart';
import 'package:fladder/util/poster_defaults.dart';
import 'package:fladder/util/themes_data.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

class _SlowStopPlayer extends MediaControlsWrapper {
  _SlowStopPlayer({required super.ref});

  int stopCalls = 0;

  @override
  bool get hasPlayer => true;

  @override
  Future<void> stop({bool keepMediaSession = false}) async {
    stopCalls++;
    ref.read(mediaPlaybackProvider.notifier).update((s) => s.copyWith(state: VideoPlayerState.disposed));
    // Simulate Jellyfin playbackStopped network latency
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

class _SlowStopPlayerNotifier extends VideoPlayerNotifier {
  _SlowStopPlayerNotifier(super.ref) {
    state = _SlowStopPlayer(ref: ref);
  }
}

final _testItem = PlaybackModel(
  playbackInfo: null,
  media: null,
  item: const ItemBaseModel(
    name: 'Test Episode',
    id: 'ep-1',
    overview: OverviewModel(),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: null,
    userData: UserData(),
    canDownload: false,
    canDelete: false,
    jellyType: null,
  ),
  bitRateOptions: {Bitrate.original: true},
);

void main() {
  testWidgets('closing player via back button (single or rapid double tap) never pops underlying app route or crashes Hero',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final dark = FladderTheme.theme(
      FladderPalette.monochromeDarkScheme,
      DynamicSchemeVariant.fidelity,
      useExactScheme: true,
    );
    final testAccount = AccountModel(
      name: 'Sightem',
      id: 'user-1',
      avatar: '',
      lastUsed: DateTime(2026),
      localPin: '',
      credentials: CredentialsModel(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaPlaybackProvider.overrideWith(
            (ref) => MediaPlaybackModel(
              duration: const Duration(minutes: 5),
              state: VideoPlayerState.fullScreen,
              playing: true,
            ),
          ),
          videoPlayerProvider.overrideWith(_SlowStopPlayerNotifier.new),
          playBackModel.overrideWith((_) => _testItem),
          pipStateProvider.overrideWith((ref) => Stream.value(false)),
          offlineStateProvider.overrideWith((ref) => false),
        ],
        child: ThemesData(
          light: dark,
          dark: dark,
          child: MaterialApp(
            theme: dark,
            darkTheme: dark,
            localizationsDelegates: FladderLocalizations.localizationsDelegates,
            home: AdaptiveLayout(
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
              child: Builder(
                builder: (homeContext) => Scaffold(
                  body: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      // Two UserIcons on screen at once (e.g. bottom tab bar + My Fladder header)
                      SizedBox(width: 24, height: 24, child: UserIcon(user: testAccount)),
                      SizedBox(width: 32, height: 32, child: UserIcon(user: testAccount)),
                      const Text('HOME_ROOT_ALIVE'),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.of(homeContext, rootNavigator: true).push(
                            MaterialPageRoute<void>(
                              builder: (_) => AdaptiveLayout(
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
                                child: Scaffold(
                                  backgroundColor: Colors.black,
                                  body: VideoPlayerNextWrapper(
                                    video: const ColoredBox(color: Colors.black, child: SizedBox.expand()),
                                    controlsBuilder: (nextUpVisible) => DesktopControls(nextUpVisible: nextUpVisible),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                        child: const Text('OPEN_PLAYER'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('HOME_ROOT_ALIVE'), findsOneWidget);

    await tester.tap(find.text('OPEN_PLAYER'));
    await tester.pumpAndSettle();
    expect(find.byIcon(LucideIcons.chevronLeft), findsOneWidget);

    // Rapidly tap Back twice while stop() is awaiting network (250ms)
    await tester.tap(find.byIcon(LucideIcons.chevronLeft));
    await tester.pump(const Duration(milliseconds: 50));
    if (find.byIcon(LucideIcons.chevronLeft).evaluate().isNotEmpty) {
      await tester.tap(find.byIcon(LucideIcons.chevronLeft), warnIfMissed: false);
    }
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Underlying home route MUST still be mounted and visible — never popped to black!
    expect(find.text('HOME_ROOT_ALIVE'), findsOneWidget);
    expect(find.byType(DesktopControls), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone landscape stays in phone layout via AppleHig.isPhoneLayout', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(852, 393);
    addTearDown(tester.view.reset);

    bool? measuredPhone;
    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveLayout(
          data: const AdaptiveLayoutModel(
            // Even when AdaptiveLayout classifies width 852 as tablet, shortestSide is 393 (< 600)
            viewSize: ViewSize.tablet,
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
          child: Builder(
            builder: (context) {
              measuredPhone = AppleHig.isPhoneLayout(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    expect(measuredPhone, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
