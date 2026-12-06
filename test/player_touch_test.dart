import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/video_player/components/video_player_next_wrapper.dart';
import 'package:fladder/screens/video_player/components/video_progress_bar.dart';
import 'package:fladder/screens/video_player/video_player_controls.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/bitrate_helper.dart';
import 'package:fladder/util/poster_defaults.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';
import 'package:fladder/wrappers/players/player_states.dart';

const videoKey = Key('video');

class _LoadedPlayer extends MediaControlsWrapper {
  _LoadedPlayer({required super.ref});

  final seeks = <Duration>[];

  @override
  final PlayerState lastState = PlayerState(playing: true);

  @override
  Future<void> pause() async => lastState.playing = false;

  @override
  Future<void> play() async => lastState.playing = true;

  @override
  Future<void> seek(Duration position) {
    seeks.add(position);
    return super.seek(position);
  }

  @override
  bool get hasPlayer => true;
}

class _LoadedPlayerNotifier extends VideoPlayerNotifier {
  _LoadedPlayerNotifier(super.ref) {
    state = _LoadedPlayer(ref: ref);
  }
}

final videoItem = PlaybackModel(
  playbackInfo: null,
  media: null,
  item: const ItemBaseModel(
    name: 'Episode',
    id: 'episode',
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

Future<void> pumpPlayer(WidgetTester tester, Size size, {double sideInset = 0, VoidCallback? onBuild}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  tester.view.padding = FakeViewPadding(left: sideInset, right: sideInset);
  tester.view.viewPadding = tester.view.padding;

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
        videoPlayerProvider.overrideWith(_LoadedPlayerNotifier.new),
        playBackModel.overrideWith((_) => videoItem),
        pipStateProvider.overrideWith((ref) => Stream.value(false)),
        offlineStateProvider.overrideWith((ref) => false),
      ],
      child: MaterialApp(
        localizationsDelegates: FladderLocalizations.localizationsDelegates,
        home: Scaffold(
          body: AdaptiveLayout(
            data: AdaptiveLayoutModel(
              viewSize: size.width >= 600 ? ViewSize.tablet : ViewSize.phone,
              layoutMode: LayoutMode.single,
              inputDevice: InputDevice.touch,
              platform: TargetPlatform.iOS,
              isDesktop: false,
              posterDefaults: const PosterDefaults(size: 100, ratio: 1),
              controller: {},
              sideBarWidth: 0,
              topBarHeight: 0,
              statusBarHeight: 0,
            ),
            child: VideoPlayerNextWrapper(
              video: const ColoredBox(key: videoKey, color: Colors.black, child: SizedBox.expand()),
              controlsBuilder: (nextUpVisible) {
                onBuild?.call();
                return DesktopControls(nextUpVisible: nextUpVisible);
              },
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('player taps, edge seeking and screen lock at $size', (tester) async {
      await pumpPlayer(tester, size);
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
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      final rightEdge = Offset(video.right - video.width * 0.05, video.center.dy);
      await tester.tapAt(rightEdge);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(rightEdge);
      await tester.pump(const Duration(milliseconds: 600));
      final scope = ProviderScope.containerOf(tester.element(find.byType(DesktopControls)));
      expect(scope.read(mediaPlaybackProvider).position, const Duration(seconds: 30));
      await tester.tapAt(video.center);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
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
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
  for (final size in const [Size(390, 844), Size(844, 390)]) {
    testWidgets('scrubbing seeks on release and preserves playback at $size', (tester) async {
      await pumpPlayer(tester, size);
      final scope = ProviderScope.containerOf(tester.element(find.byType(DesktopControls)));
      final player = scope.read(videoPlayerProvider) as _LoadedPlayer;
      final bar = tester.getRect(find.byType(VideoProgressBar));
      Offset at(double fraction) => Offset(bar.left + bar.width * fraction, bar.center.dy);

      for (final playing in [true, false]) {
        player.lastState.playing = playing;
        player.seeks.clear();
        final gesture = await tester.startGesture(at(playing ? 0.1 : 0.9));
        await gesture.moveTo(at(0.5));
        await tester.pump();
        await gesture.moveTo(at(playing ? 0.75 : 0.25));
        await tester.pump();
        expect(player.seeks, isEmpty);
        expect(player.lastState.playing, isFalse);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 300));
        expect(player.seeks, hasLength(1));
        expect(player.seeks.single.inMilliseconds, closeTo(playing ? 225000 : 75000, 1));
        expect(player.lastState.playing, playing);
      }
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }
  for (final width in [852.0, 667.0]) {
    testWidgets('landscape playback buttons have separate touch targets at width $width', (tester) async {
      await pumpPlayer(tester, Size(width, 393), sideInset: 59);
      expect(find.byIcon(LucideIcons.pictureInPicture2), findsOneWidget);
      expect(find.byIcon(LucideIcons.smartphone), findsOneWidget);
      expect(find.byIcon(LucideIcons.rotateCcw), findsOneWidget);
      expect(find.byIcon(LucideIcons.pause), findsOneWidget);
      expect(find.byIcon(LucideIcons.rotateCw), findsOneWidget);
      expect(find.byIcon(LucideIcons.gauge), findsOneWidget);
      expect(find.byIcon(LucideIcons.lock), findsOneWidget);
      expect(find.byIcon(LucideIcons.messageCircleQuestion), findsOneWidget);
      expect(find.byIcon(LucideIcons.listVideo), findsOneWidget);
      expect(find.byIcon(LucideIcons.captions), findsOneWidget);
      expect(find.byIcon(LucideIcons.ellipsis), findsOneWidget);

      expect(tester.getCenter(find.byIcon(LucideIcons.pause)).dx, closeTo(width / 2, 1));

      final utilityIcons = [
        LucideIcons.gauge,
        LucideIcons.lock,
        LucideIcons.messageCircleQuestion,
        LucideIcons.listVideo,
        LucideIcons.captions,
        LucideIcons.ellipsis,
      ];
      final bounds = [for (final icon in utilityIcons) tester.getRect(find.byIcon(icon))];
      final rowY = bounds.first.center.dy;
      expect(bounds.every((rect) => (rect.center.dy - rowY).abs() < 1), isTrue);
      for (var i = 0; i < bounds.length; i++) {
        expect(bounds[i].left, greaterThanOrEqualTo(59));
        expect(bounds[i].right, lessThanOrEqualTo(width - 59));
        for (final other in bounds.skip(i + 1)) {
          expect(bounds[i].overlaps(other), isFalse, reason: '${bounds[i]} intersects $other');
        }
      }
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  }

  testWidgets('playback ticks advance the visible timeline without rebuilding the controls', (tester) async {
    var builds = 0;
    await pumpPlayer(tester, const Size(852, 393), onBuild: () => builds++);
    final scope = ProviderScope.containerOf(tester.element(find.byType(DesktopControls)));
    final initialBuilds = builds;
    for (var second = 1; second <= 20; second++) {
      scope.read(mediaPlaybackProvider.notifier).update((state) => state.copyWith(position: Duration(seconds: second)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('00:20'), findsOneWidget);
    expect(builds - initialBuilds, 0);
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
