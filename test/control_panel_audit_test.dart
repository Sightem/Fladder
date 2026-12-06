import 'package:material_ui/material_ui.dart';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as jelly;
import 'package:fladder/l10n/generated/app_localizations.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/control_panel/control_libraries_provider.dart';
import 'package:fladder/providers/control_panel/control_tuner_edit_provider.dart';
import 'package:fladder/providers/control_panel/control_users_provider.dart';
import 'package:fladder/providers/directory_browser_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/control_panel/control_livetv/listing_provider_edit_dialog.dart';
import 'package:fladder/screens/control_panel/control_user_edit/control_user_edit_general.dart';
import 'package:fladder/screens/control_panel/control_user_edit/control_user_edit_shared.dart';
import 'package:fladder/screens/control_panel/widgets/control_panel_activity_card.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/poster_defaults.dart';

class _TestUser extends User {
  @override
  AccountModel? build() => AccountModel(
        name: 'Admin',
        id: 'admin-1',
        avatar: '',
        lastUsed: DateTime(2026),
        credentials: CredentialsModel(
          token: 'token-123',
          url: 'https://jf.example.com',
          deviceId: 'dev-admin',
        ),
      );
}

class _FakeJellyfinOpenApi extends Fake implements jelly.JellyfinOpenApi {
  String? lastPasswordUserId;
  jelly.UpdateUserPassword? lastPasswordBody;

  String? lastDevicesUserId;
  bool devicesGetCalled = false;
  List<jelly.DeviceInfoDto> devicesResponse = const [];

  String? lastDeletedLibraryName;
  bool? lastDeletedRefreshLibrary;

  jelly.MediaPathDto? lastAddedPathDto;
  String? lastRemovedPathLibraryName;
  String? lastRemovedPath;

  @override
  Future<chopper.Response<dynamic>> usersPasswordPost({
    String? userId,
    required jelly.UpdateUserPassword? body,
  }) async {
    lastPasswordUserId = userId;
    lastPasswordBody = body;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<chopper.Response<jelly.DeviceInfoDtoQueryResult>> devicesGet({
    String? userId,
  }) async {
    devicesGetCalled = true;
    lastDevicesUserId = userId;
    return chopper.Response<jelly.DeviceInfoDtoQueryResult>(
      http.Response('', 200),
      jelly.DeviceInfoDtoQueryResult(items: devicesResponse),
    );
  }

  @override
  Future<chopper.Response<dynamic>> libraryVirtualFoldersDelete({
    String? name,
    bool? refreshLibrary,
  }) async {
    lastDeletedLibraryName = name;
    lastDeletedRefreshLibrary = refreshLibrary;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<chopper.Response<dynamic>> libraryVirtualFoldersPathsPost({
    bool? refreshLibrary,
    required jelly.MediaPathDto? body,
  }) async {
    lastAddedPathDto = body;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<chopper.Response<dynamic>> libraryVirtualFoldersPathsDelete({
    String? name,
    String? path,
    bool? refreshLibrary,
  }) async {
    lastRemovedPathLibraryName = name;
    lastRemovedPath = path;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }
}

class _FakeJellyService extends Fake implements JellyService {
  _FakeJellyService(this._openApi);

  final _FakeJellyfinOpenApi _openApi;

  int getDriveLocationsCalls = 0;
  final List<String> directoryContentsPaths = <String>[];
  List<jelly.FileSystemEntryInfo> directoryEntries = const [];
  String? parentPathResponse;
  List<AccountModel> allUsers = const [];
  jelly.LibraryOptionsResultDto? availableOptionsResponse;

  @override
  jelly.JellyfinOpenApi get api => _openApi;

  @override
  Future<chopper.Response<List<AccountModel>>> getAllUsers() async {
    return chopper.Response<List<AccountModel>>(http.Response('', 200), allUsers);
  }

  @override
  Future<List<jelly.ParentalRating>> getParentalRatings() async => const [];

  @override
  Future<chopper.Response<List<jelly.VirtualFolderInfo>>> libraryVirtualFoldersGet() async {
    return chopper.Response<List<jelly.VirtualFolderInfo>>(http.Response('', 200), const []);
  }

  @override
  Future<chopper.Response<List<jelly.CultureDto>>> localizationCulturesGet() async {
    return chopper.Response<List<jelly.CultureDto>>(http.Response('', 200), const []);
  }

  @override
  Future<chopper.Response<List<jelly.CountryInfo>>> localizationCountriesGet() async {
    return chopper.Response<List<jelly.CountryInfo>>(http.Response('', 200), const []);
  }

  @override
  Future<chopper.Response<jelly.LibraryOptionsResultDto>> librariesAvailableOptionsGet({
    LibrariesAvailableOptionsGetLibraryContentType? libraryContentType,
    bool? isNewLibrary,
  }) async {
    return chopper.Response<jelly.LibraryOptionsResultDto>(
      http.Response('', 200),
      availableOptionsResponse ?? const jelly.LibraryOptionsResultDto(),
    );
  }

  @override
  Future<chopper.Response<String>> parentPathGet(String path) async {
    return chopper.Response<String>(http.Response('', 200), parentPathResponse);
  }

  @override
  Future<chopper.Response<List<jelly.FileSystemEntryInfo>>> getDriveLocations() async {
    getDriveLocationsCalls++;
    return chopper.Response<List<jelly.FileSystemEntryInfo>>(
      http.Response('', 200),
      const [jelly.FileSystemEntryInfo(name: '/', path: '/')],
    );
  }

  @override
  Future<chopper.Response<List<jelly.FileSystemEntryInfo>>> directoryContentsGet({
    required String? path,
    bool? includeFiles,
    bool? includeDirectories,
  }) async {
    if (path != null) {
      directoryContentsPaths.add(path);
    }
    return chopper.Response<List<jelly.FileSystemEntryInfo>>(
      http.Response('', 200),
      directoryEntries,
    );
  }
}

class _RealPasswordJellyApi extends JellyApi {
  _RealPasswordJellyApi(this._openApi);
  final jelly.JellyfinOpenApi _openApi;

  @override
  JellyService build() => JellyService(ref, _openApi);
}

class _FakeJellyApi extends JellyApi {
  _FakeJellyApi(this.service);

  final JellyService service;

  @override
  JellyService build() => service;
}

void main() {
  group('LiveTV DTO preservation', () {
    test('ControlTunerEdit.buildTunerHostInfo preserves deviceId, source, and id via copyWithWrapped', () {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi);
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      const original = jelly.TunerHostInfo(
        id: 'tuner-42',
        url: 'http://192.168.1.50',
        type: 'hdhomerun',
        deviceId: 'hdhr-device-999',
        source: 'auto-discovery',
        friendlyName: 'Living Room HDHR',
        tunerCount: 4,
        fallbackMaxStreamingBitrate: 30000000,
        importFavoritesOnly: true,
        allowHWTranscoding: false,
      );

      final notifier = container.read(controlTunerEditProvider(original).notifier);
      notifier.updateFriendlyName('Updated HDHR');
      notifier.updateAllowHWTranscoding(true);

      final updated = notifier.buildTunerHostInfo();
      expect(updated.id, 'tuner-42');
      expect(updated.deviceId, 'hdhr-device-999');
      expect(updated.source, 'auto-discovery');
      expect(updated.friendlyName, 'Updated HDHR');
      expect(updated.allowHWTranscoding, true);
      expect(updated.importFavoritesOnly, true);
    });

    test('buildListingsProviderInfo preserves hidden fields and does not clobber SchedulesDirect with XMLTV defaults',
        () {
      const existing = jelly.ListingsProviderInfo(
        id: 'epg-7',
        type: 'SchedulesDirect',
        username: 'old-user',
        password: 'old-password',
        listingsId: 'USA-OTA-10001',
        zipCode: '10001',
        country: 'USA',
        preferredLanguage: 'en',
        channelMappings: [jelly.NameValuePair(name: '101', value: 'CBS')],
      );

      final updated = buildListingsProviderInfo(
        existing: existing,
        selectedType: EPGProviderType.schedulesDirect,
        path: '',
        username: 'new-user',
        password: 'new-password',
        userAgent: 'ShouldBeIgnored',
        moviePrefix: 'Ignored',
        movieCategories: const ['movies'],
        newsCategories: const ['news'],
        sportsCategories: const ['sports'],
        kidsCategories: const ['kids'],
        enableAllTuners: false,
        enabledTuners: const ['tuner-1'],
      );

      expect(updated.id, 'epg-7');
      expect(updated.type, 'SchedulesDirect');
      expect(updated.username, 'new-user');
      expect(updated.password, 'new-password');
      expect(updated.listingsId, 'USA-OTA-10001');
      expect(updated.zipCode, '10001');
      expect(updated.country, 'USA');
      expect(updated.preferredLanguage, 'en');
      expect(updated.channelMappings, const [jelly.NameValuePair(name: '101', value: 'CBS')]);
      // XMLTV-only fields must not be populated with XMLTV defaults for SchedulesDirect
      expect(updated.movieCategories, isNull);
      expect(updated.newsCategories, isNull);
      expect(updated.sportsCategories, isNull);
      expect(updated.kidsCategories, isNull);
      expect(updated.userAgent, isNull);
    });
  });

  group('ControlUsers password, devices & policy toggles', () {
    test('setUserPassword delegates to JellyService.setNewPassword (currentPw only, rejects mismatch)', () async {
      final openApi = _FakeJellyfinOpenApi();
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _RealPasswordJellyApi(openApi)),
        ],
      );

      final mismatch = await container.read(controlUsersProvider.notifier).setUserPassword(
            'user-target',
            current: 'current-secret',
            newPassword: 'new-secret',
            confirmPassword: 'different-secret',
          );
      expect(mismatch, isNotNull);
      expect(mismatch, contains('400'));
      expect(openApi.lastPasswordUserId, isNull);

      final result = await container.read(controlUsersProvider.notifier).setUserPassword(
            'user-target',
            current: 'current-secret',
            newPassword: 'new-secret',
            confirmPassword: 'new-secret',
          );

      expect(result, isNull);
      expect(openApi.lastPasswordUserId, 'user-target');
      expect(openApi.lastPasswordBody?.currentPassword, isNull);
      expect(openApi.lastPasswordBody?.currentPw, 'current-secret');
      expect(openApi.lastPasswordBody?.newPw, 'new-secret');
    });

    test('saveUserPolicy and resetUserPassword safely no-op when selectedUser is null', () async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi);
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      final notifier = container.read(controlUsersProvider.notifier);
      expect(await notifier.saveUserPolicy(), isNull);
      expect(await notifier.resetUserPassword(), isFalse);
    });

    test('fetchSpecificUser fetches all server devices without userId filter', () async {
      final openApi = _FakeJellyfinOpenApi()
        ..devicesResponse = const [
          jelly.DeviceInfoDto(id: 'dev-1', name: 'TV', appName: 'Fladder'),
          jelly.DeviceInfoDto(id: 'dev-2', name: 'Phone', appName: 'Fladder'),
        ];
      final targetUser = AccountModel(
        name: 'Member',
        id: 'user-2',
        avatar: '',
        lastUsed: DateTime(2026),
        credentials: CredentialsModel.createNewCredentials(),
        policy: const jelly.UserPolicy(
          authenticationProviderId: 'default',
          passwordResetProviderId: 'default',
          enableMediaPlayback: true,
        ),
      );
      final service = _FakeJellyService(openApi)..allUsers = [targetUser];
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      await container.read(controlUsersProvider.notifier).fetchSpecificUser('user-2');

      expect(openApi.devicesGetCalled, isTrue);
      expect(openApi.lastDevicesUserId, isNull);
      expect(container.read(controlUsersProvider).availableDevices?.length, 2);
    });

    testWidgets('UserGeneralTab "Allow Media Playback" toggles enableMediaPlayback, not transcoding', (tester) async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi);
      final editedUser = AccountModel(
        name: 'Member',
        id: 'user-2',
        avatar: '',
        lastUsed: DateTime(2026),
        credentials: CredentialsModel.createNewCredentials(),
      );
      const initialPolicy = jelly.UserPolicy(
        authenticationProviderId: 'default',
        passwordResetProviderId: 'default',
        enableMediaPlayback: false,
        enableVideoPlaybackTranscoding: true,
        enableContentDeletion: false,
        enableContentDeletionFromFolders: null,
      );
      final testView = ViewModel(
        name: 'Movies',
        id: 'lib-1',
        serverId: 'srv-1',
        dateCreated: DateTime(2026),
        canDelete: false,
        canDownload: false,
        parentId: '',
        collectionType: CollectionType.movies,
        playAccess: PlayAccess.full,
        recentlyAdded: const [],
        imageData: null,
        childCount: 0,
        path: '/media/movies',
      );

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(controlUsersProvider.notifier).startEditingUser(editedUser);
      await container.read(controlUsersProvider.notifier).updateSelectedUserPolicy(initialPolicy);

      final nameController = TextEditingController(text: editedUser.name);
      addTearDown(nameController.dispose);

      late AppLocalizations l10n;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (_, child) => AdaptiveLayout(
              data: const AdaptiveLayoutModel(
                viewSize: ViewSize.desktop,
                layoutMode: LayoutMode.single,
                inputDevice: InputDevice.pointer,
                platform: TargetPlatform.linux,
                isDesktop: true,
                posterDefaults: PosterDefaults(size: 1, ratio: 1),
                controller: {},
                sideBarWidth: 0,
                topBarHeight: 0,
                statusBarHeight: 0,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Builder(
                  builder: (context) {
                    l10n = AppLocalizations.of(context);
                    return UserGeneralTab(
                      nameController: nameController,
                      currentUser: editedUser,
                      currentPolicy: initialPolicy,
                      views: [testView],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

      final mediaPlaybackTile = find.ancestor(
        of: find.text(l10n.allowMediaPlayback),
        matching: find.byType(SettingsListTileCheckbox),
      );
      await tester.ensureVisible(mediaPlaybackTile);
      await tester.tap(mediaPlaybackTile);
      await tester.pump();

      final updatedPolicy = container.read(controlUsersProvider).editingPolicy;
      expect(updatedPolicy?.enableMediaPlayback, isTrue);
      expect(updatedPolicy?.enableVideoPlaybackTranscoding, isTrue);

      // Verify null enableContentDeletionFromFolders renders folder checkbox as false (unchecked)
      final moviesTile = tester.widget<SettingsListTileCheckbox>(
        find.ancestor(
          of: find.text('Movies'),
          matching: find.byType(SettingsListTileCheckbox),
        ),
      );
      expect(moviesTile.value, isFalse);
    });
  });

  group('Access schedules helpers', () {
    test('validDynamicDaysOfWeek filters out swaggerGeneratedUnknown', () {
      final days = validDynamicDaysOfWeek();
      expect(days, isNot(contains(DynamicDayOfWeek.swaggerGeneratedUnknown)));
      expect(days, contains(DynamicDayOfWeek.sunday));
      expect(days, contains(DynamicDayOfWeek.everyday));
      expect(days, contains(DynamicDayOfWeek.weekday));
      expect(days, contains(DynamicDayOfWeek.weekend));
    });

    test('timeOfDayToAccessHour and accessHourToTimeOfDay preserve 30-min increments', () {
      expect(timeOfDayToAccessHour(const TimeOfDay(hour: 8, minute: 30)), 8.5);
      expect(timeOfDayToAccessHour(const TimeOfDay(hour: 23, minute: 30)), 23.5);
      expect(timeOfDayToAccessHour(const TimeOfDay(hour: 0, minute: 0)), 0.0);

      expect(accessHourToTimeOfDay(8.5), const TimeOfDay(hour: 8, minute: 30));
      expect(accessHourToTimeOfDay(23.5), const TimeOfDay(hour: 23, minute: 30));
      expect(accessHourToTimeOfDay(0.0), const TimeOfDay(hour: 0, minute: 0));
      expect(accessHourToTimeOfDay(null), const TimeOfDay(hour: 0, minute: 0));
      expect(accessHourToTimeOfDay(double.nan), const TimeOfDay(hour: 0, minute: 0));
    });

    testWidgets('dynamicDayOfWeekLabel renders distinct labels for everyday, weekday, and weekend', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              ctx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(dynamicDayOfWeekLabel(ctx, DynamicDayOfWeek.everyday), 'Everyday');
      expect(dynamicDayOfWeekLabel(ctx, DynamicDayOfWeek.weekday), 'Weekday');
      expect(dynamicDayOfWeekLabel(ctx, DynamicDayOfWeek.weekend), 'Weekend');
      expect(dynamicDayOfWeekLabel(ctx, DynamicDayOfWeek.monday), 'Monday');
    });
  });

  group('ControlPanelActivityCard progress & remaining duration', () {
    test('calculateActivityProgress guards null/zero/negative runtime (no NaN)', () {
      expect(
        calculateActivityProgress(currentPosition: Duration.zero, runTime: Duration.zero),
        isNull,
      );
      expect(
        calculateActivityProgress(currentPosition: const Duration(seconds: 30), runTime: null),
        isNull,
      );
      expect(
        calculateActivityProgress(currentPosition: const Duration(seconds: 30), runTime: const Duration(seconds: -5)),
        isNull,
      );
      final half = calculateActivityProgress(
        currentPosition: const Duration(minutes: 30),
        runTime: const Duration(minutes: 60),
      );
      expect(half, 0.5);
      expect(half!.isNaN, isFalse);

      final clamped = calculateActivityProgress(
        currentPosition: const Duration(minutes: 90),
        runTime: const Duration(minutes: 60),
      );
      expect(clamped, 1.0);
    });

    test('calculateRemainingDuration subtracts currentPosition from runTime', () {
      expect(
        calculateRemainingDuration(
          runTime: const Duration(minutes: 60),
          currentPosition: const Duration(minutes: 15),
        ),
        const Duration(minutes: 45),
      );
      expect(
        calculateRemainingDuration(
          runTime: null,
          currentPosition: const Duration(minutes: 10),
        ),
        Duration.zero,
      );
    });
  });

  group('DirectoryBrowser root "/" handling', () {
    test('fetchFolders("/") calls directoryContentsGet("/") instead of looping to getDriveLocations', () async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi)
        ..parentPathResponse = null
        ..directoryEntries = const [
          jelly.FileSystemEntryInfo(name: 'media', path: '/media'),
          jelly.FileSystemEntryInfo(name: 'mnt', path: '/mnt'),
        ];

      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      await container.read(directoryBrowserProvider.notifier).fetchFolders('/');

      expect(service.getDriveLocationsCalls, 0);
      expect(service.directoryContentsPaths, ['/']);
      final state = container.read(directoryBrowserProvider);
      expect(state.currentPath, '/');
      expect(state.parentFolder, isNull);
      expect(state.paths, ['/media', '/mnt']);
      expect(state.loading, isFalse);
    });
  });

  group('ControlLibraries delete, locations, and metadataSavers', () {
    test('deleteLibrary calls libraryVirtualFoldersDelete and clears selectedLibrary', () async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi);
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      final view = ViewModel(
        name: 'Anime',
        id: 'lib-anime',
        serverId: 'srv-1',
        dateCreated: DateTime(2026),
        canDelete: true,
        canDownload: false,
        parentId: '',
        collectionType: CollectionType.tvshows,
        playAccess: PlayAccess.full,
        recentlyAdded: const [],
        imageData: null,
        childCount: 0,
        path: '/media/anime',
      );

      final error = await container.read(controlLibrariesProvider.notifier).deleteLibrary(view);
      expect(error, isNull);
      expect(openApi.lastDeletedLibraryName, 'Anime');
      expect(openApi.lastDeletedRefreshLibrary, isTrue);
    });

    test('addLibraryLocation and removeLibraryLocation call path endpoints for existing libraries', () async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi);
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      final notifier = container.read(controlLibrariesProvider.notifier);
      expect(await notifier.addLibraryLocation('lib-1', 'Movies', '/media/movies'), isNull);
      expect(openApi.lastAddedPathDto?.name, 'Movies');
      expect(openApi.lastAddedPathDto?.path, '/media/movies');

      expect(await notifier.removeLibraryLocation('lib-1', 'Movies', '/media/movies'), isNull);
      expect(openApi.lastRemovedPathLibraryName, 'Movies');
      expect(openApi.lastRemovedPath, '/media/movies');
    });

    test('updateNewLibraryType populates metadataSavers from defaultEnabled savers and maps musicvideos', () async {
      final openApi = _FakeJellyfinOpenApi();
      final service = _FakeJellyService(openApi)
        ..availableOptionsResponse = const jelly.LibraryOptionsResultDto(
          metadataReaders: [
            jelly.LibraryOptionInfoDto(name: 'NfoReader', defaultEnabled: false),
          ],
          metadataSavers: [
            jelly.LibraryOptionInfoDto(name: 'NfoSaver', defaultEnabled: true),
            jelly.LibraryOptionInfoDto(name: 'DisabledSaver', defaultEnabled: false),
          ],
        );
      final container = ProviderContainer.test(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _FakeJellyApi(service)),
        ],
      );

      final notifier = container.read(controlLibrariesProvider.notifier);
      await notifier.createNewLibrary();
      await notifier.updateNewLibraryType(CollectionTypeOptions.musicvideos);

      final state = container.read(controlLibrariesProvider);
      expect(state.newVirtualFolder?.libraryOptions?.metadataSavers, ['NfoSaver']);
      expect(state.currentCollectionType, CollectionType.musicvideos);
    });
  });
}
