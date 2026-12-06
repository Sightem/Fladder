import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:chopper/chopper.dart' show Response;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as dto;
import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/album_model.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/channel_program.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/items/trick_play_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/seerr_credentials_model.dart';
import 'package:fladder/models/settings/client_settings_model.dart';
import 'package:fladder/models/settings/home_settings_model.dart';
import 'package:fladder/models/settings/key_combinations.dart';
import 'package:fladder/models/settings/subtitle_settings_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/models/syncing/transcode_music_download_model.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/seerr_service_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/routes/auto_router.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/login/lock_screen.dart';
import 'package:fladder/screens/settings/widgets/seerr_connection_dialog.dart';
import 'package:fladder/screens/shared/passcode_input.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/http_overrides_helper_io.dart';
import 'package:fladder/util/list_extensions.dart';
import 'package:fladder/util/network_http_config.dart';
import 'package:fladder/util/poster_defaults.dart';
import 'package:fladder/widgets/keyboard/slide_in_keyboard.dart';
import 'package:fladder/widgets/pip_lifecycle_controller.dart';
import 'package:fladder/widgets/shared/fladder_slider.dart';
import 'package:fladder/wrappers/media_control_wrapper.dart';

class _NoopPlayer extends MediaControlsWrapper {
  _NoopPlayer({required super.ref});

  @override
  bool get hasPlayer => false;

  @override
  Widget? videoWidget(Key key, BoxFit fit) => const ColoredBox(color: Colors.blue);

  @override
  Widget? subtitleWidget(bool showOverlay, {GlobalKey? controlsKey}) => null;
}

class _NoopPlayerNotifier extends VideoPlayerNotifier {
  _NoopPlayerNotifier(super.ref) {
    state = _NoopPlayer(ref: ref);
  }
}

class _StatefulChild extends StatefulWidget {
  const _StatefulChild();

  @override
  State<_StatefulChild> createState() => _StatefulChildState();
}

class _StatefulChildState extends State<_StatefulChild> {
  static int initCount = 0;
  static int disposeCount = 0;

  @override
  void initState() {
    super.initState();
    initCount++;
  }

  @override
  void dispose() {
    disposeCount++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Text('preserved-child');
}

class _FakeResolver implements NavigationResolver {
  _FakeResolver(this._route);

  final RouteMatch _route;
  bool? nextResult;
  PageRouteInfo? redirectedTo;

  @override
  RouteMatch get route => _route;

  @override
  String get routeName => _route.name;

  @override
  void next([bool continueNavigation = true]) {
    nextResult = continueNavigation;
  }

  @override
  void redirectUntil(
    PageRouteInfo route, {
    bool replace = false,
    OnNavigationFailure? onFailure,
  }) {
    redirectedTo = route;
    nextResult = false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRouteMatch implements RouteMatch {
  _FakeRouteMatch(this.name);

  @override
  final String name;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCurrentRoute implements RouteData {
  _FakeCurrentRoute(this.name, this.route);

  @override
  final String name;

  @override
  final RouteMatch route;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStackRouter implements StackRouter {
  _FakeStackRouter(this._current);

  final RouteData _current;
  PageRouteInfo? replacedWith;

  @override
  RouteData get current => _current;

  @override
  Future<T?> replace<T extends Object?>(PageRouteInfo route, {OnNavigationFailure? onFailure}) async {
    replacedWith = route;
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SlowLogoutSeerrService implements SeerrService {
  _SlowLogoutSeerrService(this.logoutCompleter);

  final Completer<Response<dynamic>> logoutCompleter;

  @override
  Future<Response<dynamic>> logout() => logoutCompleter.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSeerrUserNotifier extends SeerrUser {
  _FakeSeerrUserNotifier(this.onCleared);

  final VoidCallback onCleared;

  @override
  SeerrUserModel? build() => const SeerrUserModel(
        id: 1,
        displayName: 'Seerr Tester',
        email: 'tester@example.com',
        permissions: 2,
      );

  @override
  Future<SeerrUserModel?> refreshUser({bool force = false}) async => state;

  @override
  void clearUser() {
    onCleared();
    state = null;
  }
}

AccountModel _makeAccount({
  String localPin = '',
  bool isAdmin = false,
  SeerrCredentialsModel? seerrCredentials,
}) {
  return AccountModel(
    name: 'Tester',
    id: 'user-1',
    avatar: '',
    lastUsed: DateTime(2026),
    localPin: localPin,
    authMethod: Authentication.passcode,
    credentials: CredentialsModel(),
    seerrCredentials: seerrCredentials,
    policy: dto.UserPolicy(
      isAdministrator: isAdmin,
      authenticationProviderId: 'default',
      passwordResetProviderId: 'default',
    ),
  );
}

Widget _wrapWithAdaptive({
  required Widget child,
  List<dynamic> overrides = const [],
}) {
  return ProviderScope(
    overrides: overrides.cast(),
    child: MaterialApp(
      localizationsDelegates: FladderLocalizations.localizationsDelegates,
      home: AdaptiveLayout(
        data: const AdaptiveLayoutModel(
          viewSize: ViewSize.tablet,
          layoutMode: LayoutMode.dual,
          inputDevice: InputDevice.pointer,
          platform: TargetPlatform.linux,
          isDesktop: true,
          posterDefaults: PosterDefaults(size: 350, ratio: 0.55),
          controller: {},
          sideBarWidth: 0,
          topBarHeight: 0,
          statusBarHeight: 0,
        ),
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('Origin-scoped TLS override (http_overrides_helper_io)', () {
    setUp(() {
      NetworkHttpConfig.clearRegisteredOriginsForTesting();
      NetworkHttpConfig.allowSelfSignedCerts = false;
    });

    tearDown(() {
      NetworkHttpConfig.clearRegisteredOriginsForTesting();
      NetworkHttpConfig.allowSelfSignedCerts = false;
    });

    test('rejects all hosts when allowSelfSignedCerts is false', () {
      NetworkHttpConfig.registerServerUrl('https://jellyfin.lan:8920');
      expect(shouldTrustBadCertificateForHost('jellyfin.lan', 8920), isFalse);
      expect(shouldTrustBadCertificateForHost('api.github.com', 443), isFalse);
    });

    test('trusts only registered origins and rejects third-party hosts like api.github.com', () {
      NetworkHttpConfig.allowSelfSignedCerts = true;
      NetworkHttpConfig.registerServerUrl('https://jellyfin.lan:8920');
      NetworkHttpConfig.registerServerUrl('https://seerr.lan');

      expect(shouldTrustBadCertificateForHost('jellyfin.lan', 8920), isTrue);
      expect(shouldTrustBadCertificateForHost('seerr.lan', 443), isTrue);
      expect(shouldTrustBadCertificateForHost('jellyfin.lan', 443), isFalse);
      expect(shouldTrustBadCertificateForHost('api.github.com', 443), isFalse);
      expect(shouldTrustBadCertificateForHost('', 443), isFalse);
    });
  });

  group('ListExtensions (chunk, replace, random)', () {
    test('chunk preserves every element without skipping boundaries', () {
      expect([1, 2, 3, 4, 5].chunk(2).toList(), [
        [1, 2],
        [3, 4],
        [5],
      ]);
      expect([1, 2, 3, 4].chunk(2).toList(), [
        [1, 2],
        [3, 4],
      ]);
      expect([1].chunk(3).toList(), [
        [1],
      ]);
      expect(<int>[].chunk(2).toList(), isEmpty);
    });

    test('replace returns unchanged copy when entry is absent', () {
      expect([1, 2, 3].replace(99), [1, 2, 3]);
    });

    test('random does not mutate unmodifiable lists', () {
      final unmodifiable = List<int>.unmodifiable([1, 2, 3, 4, 5]);
      final shuffled = unmodifiable.random();
      expect(shuffled.length, 5);
      expect(shuffled.toSet(), {1, 2, 3, 4, 5});
      expect(unmodifiable, [1, 2, 3, 4, 5]);
    });
  });

  group('Core & Settings models hardening', () {
    test('TrickPlayModel guards zero interval/dimensions/thumbnailCount and empty maps', () {
      final zeroModel = TrickPlayModel(
        width: 0,
        height: 0,
        tileWidth: 0,
        tileHeight: 0,
        thumbnailCount: 0,
        interval: Duration.zero,
        images: const [],
      );
      expect(zeroModel.getTile(const Duration(seconds: 10)), isNull);
      expect(zeroModel.offset(const Duration(seconds: 10)), Offset.zero);

      final validModel = TrickPlayModel(
        width: 320,
        height: 180,
        tileWidth: 2,
        tileHeight: 2,
        thumbnailCount: 4,
        interval: const Duration(seconds: 10),
        images: const ['tile0.jpg'],
      );
      expect(validModel.getTile(const Duration(seconds: 40)), 'tile0.jpg');
      expect(validModel.offset(const Duration(seconds: 40)), const Offset(320, 180));

      expect(TrickPlayModel.toTrickPlayMap({}), isEmpty);
      expect(TrickPlayModel.toTrickPlayMap({'source': 'malformed'}), isEmpty);
    });

    test('ClientSettingsModel.fromJson backwards-compat and int-as-double safety', () {
      final settings = ClientSettingsModel.fromJson({
        // Intentionally omit transcodeDownloadModel (upgrade from older version)
        'transcodeMusicDownloadModel': 'corrupt-not-a-map',
        'position': '{"x":10,"y":20}',
        'size': '{"x":1920,"y":1080}',
        'themeMode': 'nonExistentMode',
        'backgroundImage': 'nonExistentBg',
        'lowResourceMode': 'nonExistentMode',
      });
      expect(settings.position.x, 10.0);
      expect(settings.size.y, 1080.0);
      expect(settings.transcodeDownloadModel, isNotNull);
      expect(settings.transcodeMusicDownloadModel, const TranscodeMusicDownloadModel());

      final homeSettings = HomeSettingsModel.fromJson({
        'screenLayouts': ['single', 'unknownMode', 42],
        'layoutStates': ['phone', 'unknownSize'],
        'homeBanner': 'unknownBanner',
      });
      expect(homeSettings.screenLayouts, {LayoutMode.single});
      expect(homeSettings.layoutStates, {ViewSize.phone});
      expect(homeSettings.homeBanner, HomeBanner.carousel);

      final videoSettings = VideoPlayerSettingsModel.fromJson({
        'allowedOrientations': ['portraitUp', 'unknownOrientation', 99],
      });
      expect(videoSettings.allowedOrientations, {DeviceOrientation.portraitUp});

      final sub = SubtitleSettingsModel.fromMap({
        'fontSize': 48,
        'fontWeight': 500,
        'verticalOffset': 0,
        'outlineSize': 2,
        'shadow': 1,
      });
      expect(sub.fontSize, 48.0);
      expect(sub.verticalOffset, 0.0);

      expect(const LocaleConvert().fromJson('en_'), const Locale('en'));
      expect(const LocaleConvert().fromJson('_US'), isNull);
    });

    test('VideoPlayerSettingsModel compares all fields via Freezed equality', () {
      final a = VideoPlayerSettingsModel(enableCrossfade: true, ambientBlur: false);
      final b = VideoPlayerSettingsModel(enableCrossfade: false, ambientBlur: false);
      final c = VideoPlayerSettingsModel(enableCrossfade: true, ambientBlur: true);
      expect(a == b, isFalse);
      expect(a == c, isFalse);
      expect(a == VideoPlayerSettingsModel(enableCrossfade: true, ambientBlur: false), isTrue);
    });

    test('selectAvailableOrSmaller does not throw on empty availableOptions', () {
      expect(selectAvailableOrSmaller(ViewSize.desktop, const {}, ViewSize.values), ViewSize.desktop);
    });

    test('KeyCombination.containsSameSet rejects null==null false positives', () {
      final a = KeyCombination(key: LogicalKeyboardKey.keyA);
      final b = KeyCombination();
      expect(a.containsSameSet(b), isFalse);
      expect(b.containsSameSet(a), isFalse);
    });

    test('UserData.determineLastUserData empty input & isPlayed zero duration', () {
      expect(UserData.determineLastUserData(const []), isNull);
      expect(UserData.determineLastUserData(const [null, null]), isNull);
      expect(UserData.isPlayed(const Duration(seconds: 5), Duration.zero), isNull);
    });

    test('ImagesData isEmpty and ==/hashCode contract', () {
      final empty = ImagesData(backDrop: const []);
      expect(empty.isEmpty, isTrue);

      final imgA = ImagesData(
        primary: ImageData(path: 'https://a/1', key: 'k1', hash: ''),
        backDrop: [ImageData(path: 'https://a/bd1', key: 'bd1', hash: '')],
      );
      final imgB = ImagesData(
        primary: ImageData(path: 'https://b/2', key: 'k2', hash: ''),
        backDrop: [ImageData(path: 'https://b/bd2', key: 'bd2', hash: '')],
      );
      expect(imgA == imgB, isFalse);
      expect(imgA == ImagesData(
        primary: ImageData(path: 'https://a/1', key: 'k1', hash: ''),
        backDrop: [ImageData(path: 'https://a/bd1', key: 'bd1', hash: '')],
      ), isTrue);
    });

    test('MediaStreamsModel.isNotEmpty true without subtitles & AlbumModel real artist IDs', () {
      final streams = MediaStreamsModel(
        versionStreams: [
          VersionStreamModel(
            name: '1080p',
            index: 0,
            id: 'src-1',
            defaultAudioStreamIndex: 1,
            defaultSubStreamIndex: -1,
            videoStreams: const [],
            audioStreams: [
              AudioStreamModel(
                displayTitle: 'English',
                name: 'English',
                codec: 'aac',
                isDefault: true,
                isExternal: false,
                index: 1,
                language: 'eng',
                channelLayout: 'stereo',
                bitDepth: 16,
                bitRate: 128000,
                channels: 2,
                profile: 'LC',
                sampleRate: 48000,
                spatialFormat: null,
              ),
            ],
            subStreams: const [],
          ),
        ],
      );
      expect(streams.isNotEmpty, isTrue);
      expect(streams.isNull, isFalse);

      final album = AlbumModel.fromBaseDto(
        const dto.BaseItemDto(
          id: 'alb-1',
          name: 'Test Album',
          albumArtists: [dto.NameGuidPair(id: 'aa-guid-1', name: 'Album Artist')],
          artistItems: [dto.NameGuidPair(id: 'ar-guid-1', name: 'Track Artist')],
          artists: ['Track Artist'],
        ),
        null,
      );
      expect(album.albumArtistIds, ['aa-guid-1']);
      expect(album.artistIds, ['ar-guid-1']);
      expect(album.artistLabel, 'Album Artist');
    });

    test('ChannelModel.copyWith preserves runtime type & Chapter.getChapterFromDuration handles 00:00', () {
      final ch = ChannelModel(
        channelId: 'ch-1',
        startDate: DateTime(2026),
        endDate: DateTime(2026, 1, 1, 1),
        iCurrentProgram: null,
        name: 'News',
        id: 'ch-1',
        overview: const OverviewModel(),
        parentId: null,
        playlistId: null,
        images: null,
        childCount: null,
        primaryRatio: null,
        userData: const UserData(),
        canDelete: false,
        canDownload: false,
        programs: const [],
      );
      final copied = ch.copyWith(name: 'News HD');
      expect(copied, isA<ChannelModel>());
      expect(copied.type, FladderItemType.tvchannel);

      final chapters = [
        Chapter(name: 'Intro', imageUrl: '', startPosition: Duration.zero),
        Chapter(name: 'Act 1', imageUrl: '', startPosition: const Duration(minutes: 2)),
      ];
      expect(chapters.getChapterFromDuration(Duration.zero)?.name, 'Intro');
      expect(chapters.getChapterFromDuration(const Duration(minutes: 2))?.name, 'Act 1');

      final prog = ChannelProgram(
        id: 'p1',
        channelId: 'ch-1',
        name: 'Show',
        officialRating: 'PG',
        productionYear: 2026,
        indexNumber: 1,
        parentIndexNumber: 1,
        isSeries: true,
        startDate: DateTime(2026),
        endDate: DateTime(2026, 1, 1, 1),
        overview: 'desc',
      );
      expect(prog.toItemBaseModel().primaryRatio, isNull);
    });
  });

  group('Router Guards (LockScreenGuard, AuthGuard, ControlPanelAdminGuard)', () {
    testWidgets('LockScreenGuard blocks navigation while locked and resolves cleanly', (tester) async {
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            lockScreenActiveProvider.overrideWith((ref) => true),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final guard = LockScreenGuard(ref: capturedRef);
      final target = _FakeRouteMatch(DashboardRoute.name);
      final current = _FakeRouteMatch(HomeRoute.name);
      final router = _FakeStackRouter(_FakeCurrentRoute(HomeRoute.name, current));
      final resolver = _FakeResolver(target);

      await guard.onNavigation(resolver, router);
      expect(resolver.redirectedTo, isA<LockRoute>());
      expect(resolver.nextResult, isFalse);

      // Already on LockRoute -> does not stack duplicate LockRoute
      final onLock = _FakeRouteMatch(LockRoute.name);
      final lockRouter = _FakeStackRouter(_FakeCurrentRoute(LockRoute.name, onLock));
      final resolver2 = _FakeResolver(target);
      await guard.onNavigation(resolver2, lockRouter);
      expect(resolver2.redirectedTo, isNull);
      expect(resolver2.nextResult, isFalse);
    });

    testWidgets('AuthGuard resolves with next(false) on same-route navigation instead of hanging', (tester) async {
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          child: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final guard = AuthGuard(ref: capturedRef);
      final sameRoute = _FakeRouteMatch(DashboardRoute.name);
      final router = _FakeStackRouter(_FakeCurrentRoute(DashboardRoute.name, sameRoute));
      final resolver = _FakeResolver(sameRoute);

      await guard.onNavigation(resolver, router);
      expect(resolver.nextResult, isFalse);
    });

    testWidgets('ControlPanelAdminGuard blocks non-admin and allows admin', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      late WidgetRef nonAdminRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              nonAdminRef = ref;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      nonAdminRef.read(userProvider.notifier).userState = _makeAccount(isAdmin: false);
      final guard = ControlPanelAdminGuard(ref: nonAdminRef);
      final cpMatch = _FakeRouteMatch(ControlUsersRoute.name);
      final router = _FakeStackRouter(_FakeCurrentRoute(DashboardRoute.name, _FakeRouteMatch(DashboardRoute.name)));

      final nonAdminResolver = _FakeResolver(cpMatch);
      await guard.onNavigation(nonAdminResolver, router);
      expect(nonAdminResolver.nextResult, isFalse);

      nonAdminRef.read(userProvider.notifier).userState = _makeAccount(isAdmin: true);
      final adminResolver = _FakeResolver(cpMatch);
      await guard.onNavigation(adminResolver, router);
      expect(adminResolver.nextResult, isTrue);
    });
  });

  group('Widget safety (verifyLocalCode, FladderSlider, SlideInKeyboard, PipLifecycleController)', () {
    testWidgets('verifyLocalCode fails closed when localPin is empty', (tester) async {
      late BuildContext capturedContext;
      await tester.pumpWidget(
        _wrapWithAdaptive(
          child: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final result = await verifyLocalCode(capturedContext, _makeAccount(localPin: ''));
      expect(result, isFalse);

      final hashed = AccountModel.hashLocalPin('1234');
      expect(hashed, isNot('1234'));
      expect(AccountModel.verifyLocalPinHash('1234', hashed), isTrue);
      expect(AccountModel.verifyLocalPinHash('0000', hashed), isFalse);
      expect(AccountModel.verifyLocalPinHash('1234', ''), isFalse);
      expect(AccountModel.verifyLocalPinHash('1234', null), isFalse);
    });

    testWidgets('FladderSlider handles max == min and divisions == 0 without crashing', (tester) async {
      double? lastChanged;
      await tester.pumpWidget(
        _wrapWithAdaptive(
          child: SizedBox(
            width: 200,
            child: FladderSlider(
              value: 0.0,
              min: 0.0,
              max: 0.0,
              divisions: 0,
              onChanged: (v) => lastChanged = v,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(FladderSlider));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(lastChanged == null || !lastChanged!.isNaN, isTrue);
    });

    testWidgets('SlideInKeyboard pressing Backspace on empty controller never crashes', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      late BuildContext capturedContext;

      await tester.pumpWidget(
        _wrapWithAdaptive(
          child: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      unawaited(openKeyboard(capturedContext, controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.backspace_rounded));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(controller.text, isEmpty);

      // Dismiss dialog cleanly
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pumpAndSettle();
      expect(isKeyboardOpen.value, isFalse);
    });

    testWidgets('PipLifecycleController preserves child tree state across minimized PiP toggle', (tester) async {
      _StatefulChildState.initCount = 0;
      _StatefulChildState.disposeCount = 0;
      final pipController = StreamController<bool>.broadcast();
      addTearDown(pipController.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            mediaPlaybackProvider.overrideWith(
              (ref) => MediaPlaybackModel(state: VideoPlayerState.minimized),
            ),
            videoPlayerProvider.overrideWith(_NoopPlayerNotifier.new),
            pipStateProvider.overrideWith((ref) => pipController.stream),
          ],
          child: const MaterialApp(
            home: PipLifecycleController(
              child: _StatefulChild(),
            ),
          ),
        ),
      );

      expect(_StatefulChildState.initCount, 1);
      expect(_StatefulChildState.disposeCount, 0);

      pipController.add(true);
      await tester.pump();
      expect(_StatefulChildState.initCount, 1);
      expect(_StatefulChildState.disposeCount, 0);

      pipController.add(false);
      await tester.pump();
      expect(_StatefulChildState.initCount, 1);
      expect(_StatefulChildState.disposeCount, 0);
    });

    testWidgets('SeerrConnectionDialog._logout still clears local credentials & caches if dismissed mid-logout',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final logoutCompleter = Completer<Response<dynamic>>();
      var seerrUserCleared = false;
      late WidgetRef capturedRef;

      final showDialogNotifier = ValueNotifier<bool>(false);
      addTearDown(showDialogNotifier.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            seerrApiProvider.overrideWithValue(_SlowLogoutSeerrService(logoutCompleter)),
            seerrUserProvider.overrideWith(() => _FakeSeerrUserNotifier(() => seerrUserCleared = true)),
          ],
          child: MaterialApp(
            localizationsDelegates: FladderLocalizations.localizationsDelegates,
            home: AdaptiveLayout(
              data: const AdaptiveLayoutModel(
                viewSize: ViewSize.tablet,
                layoutMode: LayoutMode.dual,
                inputDevice: InputDevice.pointer,
                platform: TargetPlatform.linux,
                isDesktop: true,
                posterDefaults: PosterDefaults(size: 350, ratio: 0.55),
                controller: {},
                sideBarWidth: 0,
                topBarHeight: 0,
                statusBarHeight: 0,
              ),
              child: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) {
                    capturedRef = ref;
                    return ValueListenableBuilder<bool>(
                      valueListenable: showDialogNotifier,
                      builder: (context, visible, _) =>
                          visible ? const SeerrConnectionDialog() : const SizedBox.shrink(),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      capturedRef.read(userProvider.notifier).userState = _makeAccount(
        seerrCredentials: const SeerrCredentialsModel(
          serverUrl: 'https://seerr.lan',
          apiKey: 'secret-api-key',
          sessionCookie: 'connect.sid=abc',
        ),
      );
      showDialogNotifier.value = true;
      await tester.pumpAndSettle();

      // Connected user view must be visible before tapping Logout
      expect(find.text('Seerr Tester'), findsOneWidget);
      seerrUserCleared = false;

      // Tap Logout while network request is still pending
      await tester.tap(find.byType(FilledButton).last);
      await tester.pump();

      // Dismiss/unmount dialog BEFORE logout() completes
      showDialogNotifier.value = false;
      await tester.pumpAndSettle();

      // Complete pending logout after dialog unmount
      logoutCompleter.complete(Response<dynamic>(http.Response('', 200), null));
      await tester.pumpAndSettle();

      expect(seerrUserCleared, isTrue);
      final creds = capturedRef.read(userProvider)?.seerrCredentials;
      expect(creds?.apiKey ?? '', isEmpty);
      expect(creds?.sessionCookie ?? '', isEmpty);
    });
  });
}
