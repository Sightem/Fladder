import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/jellyfin/enum_models.dart';
import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/home_model.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/items/season_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/settings/home_settings_model.dart';
import 'package:fladder/models/syncing/sync_item.dart';
import 'package:fladder/models/syncing/sync_settings_model.dart';
import 'package:fladder/models/views_model.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/favourites_provider.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/sync/sync_provider_helpers.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_bookmarks_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/screens/dashboard/mobile_home_view.dart';
import 'package:fladder/screens/details_screens/mobile_detail_view.dart';
import 'package:fladder/screens/favourites/mobile_my_fladder_view.dart';
import 'package:fladder/screens/home_screen.dart';
import 'package:fladder/screens/library_search/mobile_unified_search_view.dart';
import 'package:fladder/screens/video_player/video_player_controls.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/bitrate_helper.dart';
import 'package:fladder/util/poster_defaults.dart';
import 'package:fladder/util/themes_data.dart';
import 'package:fladder/widgets/shared/hide_on_scroll.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

class _RecordingPlayer extends MediaControlsWrapper {
  _RecordingPlayer({required super.ref});

  final List<Duration> seeks = [];
  (Duration?, Duration?)? lastAbLoop;

  @override
  bool get hasPlayer => true;

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    ref.read(mediaPlaybackProvider.notifier).update((s) => s.copyWith(position: position));
  }

  @override
  Future<void> setAbLoop(Duration? start, Duration? end) async {
    lastAbLoop = (start, end);
  }
}

class _RecordingPlayerNotifier extends VideoPlayerNotifier {
  _RecordingPlayerNotifier(super.ref) {
    state = _RecordingPlayer(ref: ref);
  }
}

class _FakeUserNotifier extends User {
  _FakeUserNotifier(this._account);
  final AccountModel? _account;

  @override
  AccountModel? build() => _account;
}

class _FakeViewsNotifier extends ViewsNotifier {
  _FakeViewsNotifier(super.ref);

  @override
  Future<ViewsModel?> fetchViews() async => state;
}

class _FakeFavouritesNotifier extends FavouritesNotifier {
  _FakeFavouritesNotifier(super.ref);

  @override
  Future<void> fetchFavourites() async {}
}

class _FakeSyncNotifier extends StateNotifier<SyncSettingsModel> implements SyncNotifier {
  _FakeSyncNotifier() : super(SyncSettingsModel());

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

MediaStreamsModel _sampleStreams({int height = 2160, int channels = 6}) {
  return MediaStreamsModel(
    versionStreamIndex: 0,
    defaultAudioStreamIndex: 1,
    defaultSubStreamIndex: -1,
    versionStreams: [
      VersionStreamModel(
        name: '4K HDR',
        index: 0,
        defaultAudioStreamIndex: 1,
        defaultSubStreamIndex: -1,
        videoStreams: [
          VideoStreamModel(
            name: 'HEVC',
            codec: 'hevc',
            isDefault: true,
            isExternal: false,
            index: 0,
            videoDoViTitle: null,
            videoRangeType: null,
            bitRate: 15000000,
            width: 3840,
            height: height,
            frameRate: 24,
          ),
        ],
        audioStreams: [
          AudioStreamModel(
            displayTitle: 'English 5.1',
            name: 'English',
            codec: 'eac3',
            isDefault: true,
            isExternal: false,
            index: 1,
            language: 'eng',
            channelLayout: '5.1',
            sampleRate: 48000,
            channels: channels,
            bitRate: 640000,
            bitDepth: 24,
            profile: null,
            spatialFormat: null,
          ),
        ],
        subStreams: const [],
      ),
    ],
  );
}

MovieModel _sampleMovie({int videoHeight = 2160}) {
  return MovieModel(
    originalTitle: 'Dune: Part Two',
    premiereDate: DateTime(2024, 3, 1),
    sortName: 'Dune Part Two',
    status: 'Released',
    name: 'Dune: Part Two',
    id: 'movie-1',
    overview: const OverviewModel(
      summary: 'Paul Atreides unites with Chani and the Fremen while seeking revenge.',
      productionYear: 2024,
      parentalRating: 'PG-13',
      runTime: Duration(minutes: 166),
      genres: ['Sci-Fi', 'Adventure'],
    ),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: 0.67,
    userData: const UserData(),
    parentImages: null,
    mediaStreams: _sampleStreams(height: videoHeight),
    chapters: [
      Chapter(name: 'Opening', imageUrl: '', startPosition: Duration.zero),
      Chapter(name: 'Arrakis', imageUrl: '', startPosition: const Duration(minutes: 18)),
    ],
    canDownload: true,
    canDelete: false,
  );
}

SeriesModel _sampleSeries() {
  final ep1 = EpisodeModel(
    seriesName: 'Severance',
    season: 1,
    episode: 1,
    episodeEnd: null,
    name: 'Good News About Hell',
    id: 'ep-1',
    location: ItemLocation.filesystem,
    overview: const OverviewModel(
      summary: 'Mark is promoted to lead a team of employees who have undergone severance.',
      runTime: Duration(minutes: 57),
    ),
    parentId: 'series-1',
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: 1.77,
    userData: const UserData(played: true),
    parentImages: null,
    mediaStreams: _sampleStreams(height: 2160),
    canDownload: true,
    canDelete: false,
  );
  final ep2 = EpisodeModel(
    seriesName: 'Severance',
    season: 1,
    episode: 2,
    episodeEnd: null,
    name: 'Half Loop',
    id: 'ep-2',
    location: ItemLocation.filesystem,
    overview: const OverviewModel(
      summary: 'The team trains new hire Helly on macrodata refinement.',
      runTime: Duration(minutes: 55),
    ),
    parentId: 'series-1',
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: 1.77,
    userData: const UserData(progress: 35),
    parentImages: null,
    mediaStreams: _sampleStreams(height: 1080),
    canDownload: true,
    canDelete: false,
  );
  return SeriesModel(
    originalTitle: 'Severance',
    sortName: 'Severance',
    status: 'Continuing',
    name: 'Severance',
    id: 'series-1',
    overview: const OverviewModel(
      summary: 'Mark leads a team of office workers whose memories have been surgically divided.',
      yearAired: 2022,
      parentalRating: 'TV-MA',
      genres: ['Drama', 'Mystery', 'Sci-Fi'],
    ),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: 1,
    primaryRatio: 0.67,
    userData: const UserData(),
    canDownload: true,
    canDelete: false,
    seasons: [
      SeasonModel(
        parentImages: null,
        seasonName: 'Season 1',
        episodes: [ep1, ep2],
        episodeCount: 2,
        seriesId: 'series-1',
        season: 1,
        seriesName: 'Severance',
        name: 'Season 1',
        id: 'season-1',
        overview: const OverviewModel(),
        parentId: 'series-1',
        playlistId: null,
        images: null,
        childCount: 2,
        primaryRatio: 0.67,
        userData: const UserData(unPlayedItemCount: 1),
        canDelete: false,
        canDownload: true,
      ),
    ],
    availableEpisodes: [ep1, ep2],
  );
}

Widget _wrapIosApp({
  required Widget child,
  required SharedPreferences prefs,
  AccountModel? account,
  Size size = const Size(390, 844),
  ThemeMode themeMode = ThemeMode.light,
  List<dynamic> extraOverrides = const [],
}) {
  final light = FladderTheme.theme(
    FladderTheme.defaultScheme(Brightness.light),
    DynamicSchemeVariant.fidelity,
  );
  final dark = FladderTheme.theme(
    FladderPalette.monochromeDarkScheme,
    DynamicSchemeVariant.fidelity,
    useExactScheme: true,
  );
  final controllers = {
    for (final tab in HomeTabs.values) tab: ScrollController(),
  };
  return ProviderScope(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      userProvider.overrideWith(() => _FakeUserNotifier(account)),
      viewsProvider.overrideWith(_FakeViewsNotifier.new),
      favouritesProvider.overrideWith(_FakeFavouritesNotifier.new),
      syncProvider.overrideWith((_) => _FakeSyncNotifier()),
      showSyncButtonProviderProvider.overrideWithValue(false),
      syncedItemProvider.overrideWith((ref, item) => Stream<SyncedItem?>.value(null)),
      offlineStateProvider.overrideWith((ref) => false),
      ...extraOverrides.cast(),
    ],
    child: ThemesData(
      light: light,
      dark: dark,
      child: MaterialApp(
        theme: light,
        darkTheme: dark,
        themeMode: themeMode,
        localizationsDelegates: FladderLocalizations.localizationsDelegates,
        home: AdaptiveLayout(
          data: AdaptiveLayoutModel(
            viewSize: size.width >= 600 ? ViewSize.tablet : ViewSize.phone,
            layoutMode: LayoutMode.single,
            inputDevice: InputDevice.touch,
            platform: TargetPlatform.iOS,
            isDesktop: false,
            posterDefaults: const PosterDefaults(size: 100, ratio: 1),
            controller: controllers,
            sideBarWidth: 0,
            topBarHeight: 0,
            statusBarHeight: 0,
          ),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MobileMovieDetailView renders real MediaStreamsModel without NoSuchMethodError in Light Mode',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final movie = _sampleMovie(videoHeight: 2160);
    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        themeMode: ThemeMode.light,
        child: MobileMovieDetailView(
          details: movie,
          onRefresh: () async {},
          extraActions: (_) => const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Dune: Part Two'), findsOneWidget);
    expect(find.text('4K'), findsOneWidget);
    expect(find.text('5.1'), findsOneWidget);
    expect(find.text('0p'), findsNothing);

    // FladderDarkScope guarantees BOTH Material & Cupertino dark theme even under ThemeMode.light
    final titleContext = tester.element(find.text('Dune: Part Two'));
    expect(Theme.of(titleContext).brightness, Brightness.dark);
    expect(CupertinoTheme.of(titleContext).brightness, Brightness.dark);

    // Switch to Chapters and Details tabs cleanly
    await tester.tap(find.text('Chapters'));
    await tester.pumpAndSettle();
    expect(find.text('Arrakis'), findsOneWidget);

    await tester.ensureVisible(find.text('Details & Info'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Details & Info'));
    await tester.pumpAndSettle();
    expect(find.text('Sci-Fi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('MobileMovieDetailView skips height badge when VideoStreamModel.height == 0', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final movie = _sampleMovie(videoHeight: 0);
    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        child: MobileMovieDetailView(
          details: movie,
          onRefresh: () async {},
          extraActions: (_) => const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0p'), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('MobileSeriesDetailView renders episodes, metadata, and opens Seasons sheet cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    final series = _sampleSeries();
    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        themeMode: ThemeMode.light,
        child: MobileSeriesDetailView(
          details: series,
          onRefresh: () async {},
          extraActions: (_) => const [],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Severance'), findsOneWidget);
    expect(find.text('1 Season'), findsOneWidget);
    expect(find.textContaining('S1:E2'), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('1. Good News About Hell'), findsOneWidget);
    expect(find.text('2. Half Loop'), findsOneWidget);

    // Open Seasons sheet
    await tester.ensureVisible(find.text('Season 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Season 1'));
    await tester.pumpAndSettle();
    expect(find.text('Seasons'), findsOneWidget);
    expect(find.text('Viewing'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('MobileHomeView renders cleanly in portrait & landscape and handles filters without overflow',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final movie = _sampleMovie();

    // Landscape phone (844x390)
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        size: const Size(844, 390),
        child: MobileHomeView(
          dashboardData: HomeModel(resumeVideo: [movie]),
          homeCarouselItems: [movie],
          combinedItems: [movie],
          visibleSections: const [],
          homeSettings: HomeSettingsModel(),
          onRefresh: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Dune: Part Two'), findsAtLeastNWidgets(1));
    // Music chip hidden when server has no music library
    expect(find.text('Music'), findsNothing);

    // Filter to Shows (0 items) -> shows clean empty filter state + Show All button
    await tester.tap(find.text('Shows'));
    await tester.pumpAndSettle();
    expect(find.text('No shows available yet'), findsOneWidget);
    await tester.tap(find.text('Show All'));
    await tester.pumpAndSettle();
    expect(find.text('Dune: Part Two'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('MobileMyFladderView handles long usernames at 375px without RenderFlex overflow and shows empty state',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.reset);

    final longUserAccount = AccountModel(
      name: 'VeryLongJellyfinUsernameExceedingBounds',
      id: 'user-long',
      avatar: '',
      lastUsed: DateTime(2026),
      localPin: '',
      credentials: CredentialsModel(),
    );

    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        account: longUserAccount,
        size: const Size(375, 812),
        child: const MobileMyFladderView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('VeryLongJellyfinUsernameExceedingBounds'), findsOneWidget);
    expect(find.text('Your list is empty'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('MobileUnifiedSearchView mounts on HomeTabs.search and clears query cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        child: const Scaffold(body: MobileUnifiedSearchView()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('All'), findsOneWidget);
    expect(find.text('In Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('HideOnScroll resets to visible on tab controller switch', (tester) async {
    final c1 = ScrollController();
    final c2 = ScrollController();
    addTearDown(() {
      c1.dispose();
      c2.dispose();
    });

    Widget buildHarness(ScrollController activeController) {
      return MaterialApp(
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
          child: Scaffold(
            body: ListView.builder(
              controller: activeController,
              itemCount: 50,
              itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Item $i')),
            ),
            bottomNavigationBar: HideOnScroll(
              controller: activeController,
              child: const SizedBox(height: 54, child: Text('TAB_BAR')),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(buildHarness(c1));
    await tester.pumpAndSettle();

    // Scroll down > 50px to hide tab bar (first tick initializes baseline, second scrolls past threshold)
    c1.jumpTo(10);
    await tester.pump();
    c1.jumpTo(180);
    await tester.pumpAndSettle();
    var align = tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
    expect(align.heightFactor, 0.0);

    // Switch controller (simulating switching tabs) -> tab bar MUST reappear
    await tester.pumpWidget(buildHarness(c2));
    await tester.pumpAndSettle();
    align = tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));
    expect(align.heightFactor, 1.0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Mobile player skip buttons respect configured skipBack/skipForward duration & AbLoop guards equal points',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(844, 390);
    addTearDown(tester.view.reset);

    late _RecordingPlayer recordingPlayer;
    final customAccount = AccountModel(
      name: 'Tester',
      id: 'user-skip',
      avatar: '',
      lastUsed: DateTime(2026),
      localPin: '',
      credentials: CredentialsModel(),
      userSettings: UserSettings(
        skipBackDuration: const Duration(seconds: 10),
        skipForwardDuration: const Duration(seconds: 30),
      ),
    );
    final movie = _sampleMovie();

    await tester.pumpWidget(
      _wrapIosApp(
        prefs: prefs,
        account: customAccount,
        size: const Size(844, 390),
        extraOverrides: [
          mediaPlaybackProvider.overrideWith(
            (ref) => MediaPlaybackModel(
              position: const Duration(seconds: 100),
              duration: const Duration(minutes: 10),
              state: VideoPlayerState.fullScreen,
              playing: true,
            ),
          ),
          videoPlayerProvider.overrideWith((ref) {
            final notifier = _RecordingPlayerNotifier(ref);
            recordingPlayer = notifier.state as _RecordingPlayer;
            return notifier;
          }),
          playBackModel.overrideWith(
            (_) => PlaybackModel(
              playbackInfo: null,
              media: null,
              item: movie,
              bitRateOptions: {Bitrate.original: true},
            ),
          ),
          pipStateProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: const Scaffold(
          backgroundColor: Colors.black,
          body: SizedBox.expand(child: DesktopControls(nextUpVisible: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Rewind 10s'), findsOneWidget);
    expect(find.byTooltip('Forward 30s'), findsOneWidget);

    // Tap Rewind 10s -> should seek from 100s to 90s (NOT 85s!)
    await tester.tap(find.byTooltip('Rewind 10s'));
    await tester.pump();
    expect(recordingPlayer.seeks.last, const Duration(seconds: 90));

    // Tap Forward 30s -> should seek from 90s to 120s (NOT 105s!)
    await tester.tap(find.byTooltip('Forward 30s'));
    await tester.pump();
    expect(recordingPlayer.seeks.last, const Duration(seconds: 120));

    // Verify AbLoop equal-point guard passes (null, null) instead of freezing mpv
    final container = ProviderScope.containerOf(tester.element(find.byType(DesktopControls)));
    container.read(abLoopProvider.notifier).setPointA(const Duration(seconds: 50));
    container.read(abLoopProvider.notifier).setPointB(const Duration(seconds: 50));
    expect(recordingPlayer.lastAbLoop, (null, null));

    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('AppleHig.isPhoneLayout returns false on 960x540 Android TV / dPad', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 540);
    addTearDown(tester.view.reset);

    bool? measuredPhone;
    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveLayout(
          data: const AdaptiveLayoutModel(
            viewSize: ViewSize.television,
            layoutMode: LayoutMode.single,
            inputDevice: InputDevice.dPad,
            platform: TargetPlatform.android,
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
    expect(measuredPhone, isFalse);
  });
}
