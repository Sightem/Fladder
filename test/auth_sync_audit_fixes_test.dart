import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as dl;
import 'package:chopper/chopper.dart' as chopper;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/settings/arguments_model.dart';
import 'package:fladder/models/syncing/download_stream.dart';
import 'package:fladder/models/syncing/sync_item.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/arguments_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart' as connectivity;
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/shared_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/services/local_network_permission.dart';
import 'package:fladder/services/local_pin_hasher.dart';
import 'package:fladder/providers/sync/sync_provider_media.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/util/application_info.dart';

class _FakeConnectivity extends connectivity.ConnectivityStatus {
  int checkCount = 0;

  @override
  connectivity.ConnectionState build() {
    ref.listen(
      userProvider.select(
        (value) => (
          value?.id,
          value?.credentials.serverId,
          value?.credentials.url,
          value?.credentials.localUrl,
        ),
      ),
      (previous, next) {
        if (previous == next) return;
        if (next.$1 == null) {
          ref.read(connectivity.localConnectionAvailableProvider.notifier).state = false;
          state = connectivity.ConnectionState.wifi;
          return;
        }
        checkConnectivity(immediate: true);
      },
    );
    return connectivity.ConnectionState.wifi;
  }

  void forceOffline() {
    state = connectivity.ConnectionState.offline;
  }

  @override
  Future<void> checkConnectivity({bool immediate = false}) async {
    checkCount++;
    state = connectivity.ConnectionState.wifi;
  }

  @override
  Future<void> checkConnectivityThrottled() async {}

  @override
  Future<void> waitForProbe() async {}
}

class _NoOpChain<T> implements chopper.Chain<T> {
  _NoOpChain(this.request, this.onProceed);

  @override
  final chopper.Request request;

  final Future<chopper.Response<T>> Function(chopper.Request req) onProceed;

  @override
  FutureOr<chopper.Response<T>> proceed(chopper.Request request) => onProceed(request);
}

class _FakeJellyApi extends JellyApi {
  _FakeJellyApi(this._fakeApi);
  final JellyfinOpenApi _fakeApi;

  @override
  JellyService build() => JellyService(ref, _fakeApi);
}

class _CapturingJellyfinOpenApi extends Fake implements JellyfinOpenApi {
  String? capturedUserId;
  UpdateUserPassword? capturedBody;
  int passwordPostCalls = 0;
  int displayPreferencesPostCalls = 0;
  final List<LibraryVirtualFoldersPostCollectionType?> capturedCollectionTypes = [];

  @override
  Future<chopper.Response<dynamic>> usersPasswordPost({
    String? userId,
    required UpdateUserPassword? body,
  }) async {
    passwordPostCalls++;
    capturedUserId = userId;
    capturedBody = body;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<chopper.Response<DisplayPreferencesDto>> displayPreferencesDisplayPreferencesIdGet({
    required String? displayPreferencesId,
    String? userId,
    required String? $client,
  }) async {
    return chopper.Response<DisplayPreferencesDto>(
      http.Response('', 200),
      const DisplayPreferencesDto(id: 'usersettings', $Client: 'fladder'),
    );
  }

  @override
  Future<chopper.Response<dynamic>> displayPreferencesDisplayPreferencesIdPost({
    required String? displayPreferencesId,
    String? userId,
    required String? $client,
    required DisplayPreferencesDto? body,
  }) async {
    displayPreferencesPostCalls++;
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<chopper.Response<dynamic>> libraryVirtualFoldersPost({
    String? name,
    LibraryVirtualFoldersPostCollectionType? collectionType,
    List<String>? paths,
    bool? refreshLibrary,
    required AddVirtualFolderDto? body,
  }) async {
    capturedCollectionTypes.add(collectionType);
    return chopper.Response<dynamic>(http.Response('', 204), null);
  }
}

AccountModel _makeAccount({
  required String id,
  required String serverId,
  String url = 'https://jellyfin.example.com',
  String? localUrl,
  String token = 'test-token',
  String localPin = '',
  Authentication authMethod = Authentication.autoLogin,
}) {
  return AccountModel(
    name: 'User $id',
    id: id,
    avatar: '',
    lastUsed: DateTime.now(),
    authMethod: authMethod,
    localPin: localPin,
    credentials: CredentialsModel(
      token: token,
      url: url,
      localUrl: localUrl,
      serverName: 'Server $serverId',
      serverId: serverId,
      deviceId: 'device-$id',
    ),
  );
}

void main() {
  group('LocalPinHasher & PIN storage migration', () {
    test('Pure-Dart SHA-256 matches FIPS 180-4 test vectors', () {
      expect(
        LocalPinHasher.sha256Hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        LocalPinHasher.sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        LocalPinHasher.sha256Hex(utf8.encode('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq')),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('hash generates unique salts and verifies accurately', () {
      final hashA = LocalPinHasher.hash('1234');
      final hashB = LocalPinHasher.hash('1234');
      expect(hashA, isNot(equals(hashB)));
      expect(LocalPinHasher.isHashed(hashA), isTrue);
      expect(LocalPinHasher.needsMigration(hashA), isFalse);
      expect(LocalPinHasher.verify('1234', hashA), isTrue);
      expect(LocalPinHasher.verify('1234', hashB), isTrue);
      expect(LocalPinHasher.verify('1235', hashA), isFalse);
      expect(LocalPinHasher.verify('', hashA), isFalse);
      expect(LocalPinHasher.verify('1234', ''), isFalse);
    });

    test('legacy plaintext PINs verify and are flagged for migration', () {
      expect(LocalPinHasher.isHashed('4321'), isFalse);
      expect(LocalPinHasher.needsMigration('4321'), isTrue);
      expect(LocalPinHasher.verify('4321', '4321'), isTrue);
      expect(LocalPinHasher.verify('0000', '4321'), isFalse);

      final deterministicSalt = Uint8List.fromList(List.generate(16, (i) => i));
      final upgraded = LocalPinHasher.hash('4321', salt: deterministicSalt);
      expect(LocalPinHasher.isHashed(upgraded), isTrue);
      expect(LocalPinHasher.verify('4321', upgraded), isTrue);
      expect(LocalPinHasher.ensureHashed(upgraded), equals(upgraded));
    });

    test('SharedHelper hashes plaintext localPin before writing to SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final helper = SharedHelper(sharedPreferences: prefs);

      final account = _makeAccount(
        id: 'u1',
        serverId: 's1',
        localPin: '9876',
        authMethod: Authentication.passcode,
      );

      await helper.addAccount(account);

      final rawStored = prefs.getStringList('loginCredentialsKey') ?? [];
      expect(rawStored, hasLength(1));
      expect(rawStored.first, isNot(contains('"localPin":"9876"')));

      final restored = helper.getAccounts().single;
      expect(LocalPinHasher.isHashed(restored.localPin), isTrue);
      expect(restored.hasLegacyPlaintextPin, isFalse);
      expect(restored.verifyLocalPin('9876'), isTrue);
      expect(restored.verifyLocalPin('0000'), isFalse);
      expect(AccountModel.verifyLocalPinHash('9876', null), isFalse);
      expect(AccountModel.verifyLocalPinHash('9876', ''), isFalse);

      final legacyAccount = _makeAccount(
        id: 'u2',
        serverId: 's1',
        localPin: '2468',
        authMethod: Authentication.passcode,
      );
      expect(legacyAccount.hasLegacyPlaintextPin, isTrue);
      expect(legacyAccount.verifyLocalPin('2468'), isTrue);
      expect(AccountModel.hashLocalPin('2468'), startsWith('v1\$'));
    });
  });

  group('Sync path traversal sanitization & isWithin enforcement', () {
    test('sanitizeSyncPathSegment neutralizes traversal and illegal characters', () {
      expect(sanitizeSyncPathSegment('../../etc/passwd'), isNot(contains('..')));
      expect(sanitizeSyncPathSegment('../../etc/passwd'), isNot(contains('/')));
      expect(sanitizeSyncPathSegment(r'..\..\windows\system32'), isNot(contains(r'\')));
      expect(sanitizeSyncPathSegment('English / SDH'), equals('English _ SDH'));
      expect(sanitizeSyncPathSegment('..'), equals('item'));
      expect(sanitizeSyncPathSegment('.'), equals('item'));
      expect(sanitizeSyncPathSegment('   '), equals('item'));
    });

    test('resolveSafeSyncPath guarantees containment within baseDir', () {
      final baseDir = Directory.systemTemp.createTempSync('fladder_sync_path_test_');
      addTearDown(() => baseDir.deleteSync(recursive: true));

      final evil1 = resolveSafeSyncPath(baseDir.path, '../../../etc/passwd');
      final evil2 = resolveSafeSyncPath(baseDir.path, 'English / SDH.eng.srt');
      final evil3 = resolveSafeSyncPath(baseDir.path, '..');

      expect(isSafePathWithin(baseDir.path, evil1), isTrue);
      expect(isSafePathWithin(baseDir.path, evil2), isTrue);
      expect(isSafePathWithin(baseDir.path, evil3), isTrue);

      expect(isSafePathWithin(baseDir.path, '${baseDir.path}/../escape'), isFalse);
      expect(isSafePathWithin(baseDir.path, '${baseDir.path}_other/file.mp4'), isFalse);
      expect(isSafePathWithin(baseDir.path, baseDir.path), isFalse);
    });

    test('replaceSyncFileExtension handles missing extensions and unsafe names', () {
      expect(replaceSyncFileExtension('movie', 'id1', '.mp4'), equals('movie.mp4'));
      expect(replaceSyncFileExtension('movie.mkv', 'id1', '.mp4'), equals('movie.mp4'));
      expect(replaceSyncFileExtension('', 'id1', '.mp4'), equals('id1.mp4'));
      expect(replaceSyncFileExtension(null, 'id1', 'mkv'), equals('id1.mkv'));
      final traversal = replaceSyncFileExtension('../../evil', 'id1', '.mp4');
      expect(traversal, isNot(contains('..')));
      expect(traversal, isNot(contains('/')));
      expect(traversal.endsWith('.mp4'), isTrue);
    });
  });

  group('URL normalization, scheme filtering & same-origin header isolation', () {
    test('buildServerUriFromBase rejects non-HTTP(S) absolute URLs', () {
      expect(
        buildServerUriFromBase('https://jellyfin.example.com', relativeUrl: 'javascript:alert(1)'),
        isNull,
      );
      expect(
        buildServerUriFromBase('https://jellyfin.example.com', relativeUrl: 'file:///etc/passwd'),
        isNull,
      );
      expect(
        buildServerUriFromBase('https://jellyfin.example.com', relativeUrl: 'ftp://evil.com/file.mkv'),
        isNull,
      );
      expect(
        buildServerUriFromBase('https://jellyfin.example.com/jf', relativeUrl: '/Videos/123/stream?Static=true')
            ?.toString(),
        equals('https://jellyfin.example.com/jf/Videos/123/stream?Static=true'),
      );
      expect(
        buildServerUriFromBase('https://jellyfin.example.com', relativeUrl: 'https://cdn.example.com/stream.mp4')
            ?.toString(),
        equals('https://cdn.example.com/stream.mp4'),
      );
    });

    test('shouldAttachAuthHeadersToDownloadUrl enforces exact origin match', () {
      expect(
        shouldAttachAuthHeadersToDownloadUrl(
          'https://jellyfin.example.com/Videos/1/stream',
          'https://jellyfin.example.com',
        ),
        isTrue,
      );
      expect(
        shouldAttachAuthHeadersToDownloadUrl(
          'https://jellyfin.example.com:443/Videos/1/stream',
          'https://jellyfin.example.com',
        ),
        isTrue,
      );
      expect(
        shouldAttachAuthHeadersToDownloadUrl(
          'https://evil.example.com/Videos/1/stream',
          'https://jellyfin.example.com',
        ),
        isFalse,
      );
      expect(
        shouldAttachAuthHeadersToDownloadUrl(
          'http://jellyfin.example.com/Videos/1/stream',
          'https://jellyfin.example.com',
        ),
        isFalse,
      );
      expect(
        shouldAttachAuthHeadersToDownloadUrl(
          'https://jellyfin.example.com:8443/Videos/1/stream',
          'https://jellyfin.example.com',
        ),
        isFalse,
      );
    });

    test('normalizeUrl returns empty string instead of throwing on invalid URLs', () {
      expect(normalizeUrl(''), isEmpty);
      expect(normalizeUrl('   '), isEmpty);
      expect(normalizeUrl('http://host:notaport'), isEmpty);
      expect(normalizeUrl('http://[::1'), isEmpty);
      expect(normalizeUrl('https://jellyfin.example.com:8096'), equals('https://jellyfin.example.com:8096'));
      expect(normalizeUrl('jellyfin.example.com'), equals('http://jellyfin.example.com'));
    });
  });

  group('ConnectivityStatus logout/re-login recovery', () {
    test('logging out while offline and logging into another user with null localUrl recovers online', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final fakeConnectivity = _FakeConnectivity();
      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          connectivity.connectivityStatusProvider.overrideWith(() => fakeConnectivity),
        ],
      );

      // Initialize connectivity provider & log in User A (no localUrl).
      expect(container.read(connectivity.connectivityStatusProvider), connectivity.ConnectionState.wifi);
      final userA = _makeAccount(id: 'user-a', serverId: 'srv-1', localUrl: null);
      container.read(userProvider.notifier).userState = userA;
      final probesAfterUserA = fakeConnectivity.checkCount;
      expect(probesAfterUserA, greaterThanOrEqualTo(1));

      // Simulate User A going offline.
      fakeConnectivity.forceOffline();
      expect(container.read(connectivity.offlineStateProvider), isTrue);

      // Log out User A -> must clear offline state and localConnectionAvailableProvider.
      container.read(userProvider.notifier).clear();
      expect(container.read(connectivity.connectivityStatusProvider), isNot(connectivity.ConnectionState.offline));
      expect(container.read(connectivity.offlineStateProvider), isFalse);

      // Log in User B (also localUrl == null) -> must trigger a fresh probe and stay online.
      final userB = _makeAccount(id: 'user-b', serverId: 'srv-2', localUrl: null);
      container.read(userProvider.notifier).userState = userB;
      expect(fakeConnectivity.checkCount, greaterThan(probesAfterUserA));
      expect(container.read(connectivity.offlineStateProvider), isFalse);
      expect(container.read(connectivity.connectivityStatusProvider), connectivity.ConnectionState.wifi);
    });

    test('mapConnectivityResults classifies transports accurately', () {
      expect(connectivity.mapConnectivityResults([ConnectivityResult.wifi]), connectivity.ConnectionState.wifi);
      expect(connectivity.mapConnectivityResults([ConnectivityResult.none]), connectivity.ConnectionState.offline);
      expect(connectivity.mapConnectivityResults([ConnectivityResult.other]), isNull);
    });
  });

  group('SyncedItem corrupt JSON resilience & div-by-zero safety', () {
    test('corrupt data.json and overlay.json do not throw', () {
      final dir = Directory.systemTemp.createTempSync('fladder_corrupt_sync_');
      addTearDown(() => dir.deleteSync(recursive: true));

      File('${dir.path}/data.json').writeAsStringSync('{truncated json');
      File('${dir.path}/overlay.json').writeAsStringSync('{also broken');

      final item = SyncedItem(
        id: 'corrupt-1',
        userId: 'u1',
        path: dir.path,
        videoFileName: 'video.mp4',
      );

      expect(item.data, isNull);
      expect(item.isTranscoded, isFalse);
      expect(item.createItemModel(null), isNull);
    });

    test('valid data.json still loads if overlay.json is corrupt', () {
      final dir = Directory.systemTemp.createTempSync('fladder_corrupt_overlay_');
      addTearDown(() => dir.deleteSync(recursive: true));

      File('${dir.path}/data.json').writeAsStringSync(jsonEncode({
        'Id': 'movie-1',
        'Name': 'Test Movie',
        'Type': 'Movie',
      }));
      File('${dir.path}/overlay.json').writeAsStringSync('{broken overlay');

      final item = SyncedItem(
        id: 'movie-1',
        userId: 'u1',
        path: dir.path,
        videoFileName: 'movie.mp4',
      );

      expect(item.data?.id, equals('movie-1'));
      expect(item.isTranscoded, isFalse);
    });

    test('calculatePlaybackProgressPercent guards null/zero runtime and clamps', () {
      expect(calculatePlaybackProgressPercent(const Duration(seconds: 30), null), equals(0.0));
      expect(calculatePlaybackProgressPercent(const Duration(seconds: 30), Duration.zero), equals(0.0));
      expect(
        calculatePlaybackProgressPercent(const Duration(seconds: 30), const Duration(seconds: 60)),
        closeTo(50.0, 0.001),
      );
      expect(
        calculatePlaybackProgressPercent(const Duration(seconds: 120), const Duration(seconds: 60)),
        equals(100.0),
      );
    });

    test('DownloadStream.copyWith preserves and updates isTranscoding', () {
      final stream = DownloadStream(
        id: 'item-1',
        isTranscoding: true,
        status: dl.TaskStatus.running,
      );
      expect(stream.copyWith(progress: 0.5).isTranscoding, isTrue);
      expect(stream.copyWith(isTranscoding: false).isTranscoding, isFalse);
    });
  });

  group('JellyRequest idempotent-only retries & missing credentials', () {
    Future<ProviderContainer> createContainer({AccountModel? user}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          connectivity.connectivityStatusProvider.overrideWith(_FakeConnectivity.new),
          applicationInfoProvider.overrideWith(
            (ref) => ApplicationInfo(
              name: 'Fladder',
              version: '1.0.0',
              buildNumber: '1',
              platform: TargetPlatform.linux,
            ),
          ),
          argumentsStateProvider.overrideWith(
            (ref) => ArgumentsModel(htpcMode: false, leanBackMode: false, newWindow: false),
          ),
        ],
      );
      if (user != null) {
        container.read(userProvider.notifier).userState = user;
      }
      return container;
    }

    test('GET retries on IOException up to 3 times and succeeds on retry', () async {
      final container = await createContainer(user: _makeAccount(id: 'u1', serverId: 's1'));
      final interceptorProvider = Provider<JellyRequest>((ref) => JellyRequest(ref));
      final interceptor = container.read(interceptorProvider);

      var attempts = 0;
      final req = chopper.Request('GET', Uri.parse('/Items'), Uri.parse('https://jellyfin.example.com'));
      final response = await interceptor.intercept<String>(
        _NoOpChain<String>(req, (r) async {
          attempts++;
          if (attempts < 3) {
            throw const SocketException('transient disconnect');
          }
          return chopper.Response<String>(http.Response('ok', 200), 'ok');
        }),
      );

      expect(attempts, equals(3));
      expect(response.body, equals('ok'));
    });

    test('POST and DELETE are NEVER retried on IOException or TimeoutException', () async {
      final container = await createContainer(user: _makeAccount(id: 'u1', serverId: 's1'));
      final interceptorProvider = Provider<JellyRequest>((ref) => JellyRequest(ref));
      final interceptor = container.read(interceptorProvider);

      for (final method in ['POST', 'DELETE', 'PUT']) {
        var attempts = 0;
        final req = chopper.Request(method, Uri.parse('/Items/1'), Uri.parse('https://jellyfin.example.com'));
        await expectLater(
          () async => await interceptor.intercept<String>(
            _NoOpChain<String>(req, (r) async {
              attempts++;
              throw TimeoutException('timed out');
            }),
          ),
          throwsA(isA<TimeoutException>()),
        );
        expect(attempts, equals(1), reason: '$method must not be automatically retried');
      }
    });

    test('missing credentials throws HttpException rather than UnimplementedError', () async {
      final container = await createContainer(user: null);
      final interceptorProvider = Provider<JellyRequest>((ref) => JellyRequest(ref));
      final interceptor = container.read(interceptorProvider);

      final req = chopper.Request('GET', Uri.parse('/Items'), Uri.parse('https://jellyfin.example.com'));
      await expectLater(
        () async => await interceptor.intercept<String>(
          _NoOpChain<String>(req, (r) async => chopper.Response<String>(http.Response('ok', 200), 'ok')),
        ),
        throwsA(isA<HttpException>()),
      );
    });
  });

  group('isLocalNetworkUrl IPv6 fc/fd fix', () {
    test('does not misclassify public domains starting with fc or fd as local', () {
      expect(isLocalNetworkUrl('https://fcdn.example.com'), isFalse);
      expect(isLocalNetworkUrl('https://fdroid.org'), isFalse);
      expect(isLocalNetworkUrl('https://fc2.com:8096'), isFalse);
      expect(isLocalNetworkUrl('fd.media.example.net'), isFalse);
    });

    test('still recognizes IPv6 ULA/link-local/loopback and IPv4 private addresses', () {
      expect(isLocalNetworkUrl('http://[::1]:8096'), isTrue);
      expect(isLocalNetworkUrl('http://[fd00::1]:8096'), isTrue);
      expect(isLocalNetworkUrl('http://[fc00::1]:8096'), isTrue);
      expect(isLocalNetworkUrl('http://[fe80::1]:8096'), isTrue);
      expect(isLocalNetworkUrl('http://192.168.1.10:8096'), isTrue);
      expect(isLocalNetworkUrl('http://10.0.0.5:8096'), isTrue);
      expect(isLocalNetworkUrl('http://172.16.0.1:8096'), isTrue);
      expect(isLocalNetworkUrl('http://localhost:8096'), isTrue);
      expect(isLocalNetworkUrl('http://jellyfin.local:8096'), isTrue);
    });
  });

  group('JellyService.setNewPassword currentPw mapping', () {
    test('maps currentPassword to currentPw and rejects mismatched confirmPassword', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeApi = _CapturingJellyfinOpenApi();

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      final serviceProvider = Provider<JellyService>((ref) => JellyService(ref, fakeApi));
      final service = container.read(serviceProvider);

      // Mismatched confirmation must fail with 400 and never call API.
      final mismatch = await service.setNewPassword(
        userId: 'user-1',
        currentPassword: 'old-password',
        newPassword: 'new-password',
        confirmPassword: 'different-password',
      );
      expect(mismatch.isSuccessful, isFalse);
      expect(mismatch.statusCode, equals(400));
      expect(fakeApi.passwordPostCalls, equals(0));

      // Matching confirmation must send currentPw == currentPassword and newPw == newPassword.
      final ok = await service.setNewPassword(
        userId: 'user-1',
        currentPassword: 'old-password',
        newPassword: 'new-password',
        confirmPassword: 'new-password',
      );
      expect(ok.isSuccessful, isTrue);
      expect(fakeApi.passwordPostCalls, equals(1));
      expect(fakeApi.capturedUserId, equals('user-1'));
      expect(fakeApi.capturedBody?.currentPw, equals('old-password'));
      expect(fakeApi.capturedBody?.newPw, equals('new-password'));
      expect(fakeApi.capturedBody?.currentPassword, isNull);
    });

    test('virtualFoldersPost preserves musicvideos and boxsets collection types', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeApi = _CapturingJellyfinOpenApi();

      final container = ProviderContainer.test(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      final service = container.read(Provider<JellyService>((ref) => JellyService(ref, fakeApi)));

      await service.virtualFoldersPost(
        newFolder: const VirtualFolderInfo(name: 'MV', collectionType: CollectionTypeOptions.musicvideos),
      );
      await service.virtualFoldersPost(
        newFolder: const VirtualFolderInfo(name: 'Sets', collectionType: CollectionTypeOptions.boxsets),
      );

      expect(
        fakeApi.capturedCollectionTypes,
        equals([
          LibraryVirtualFoldersPostCollectionType.musicvideos,
          LibraryVirtualFoldersPostCollectionType.boxsets,
        ]),
      );
    });
  });

  group('User.updateCustomConfig cancellation safety', () {
    test('logout, direct user switch, and dispose within 1s cancel cleanly with no unhandled errors', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final fakeApi = _CapturingJellyfinOpenApi();
      final uncaughtErrors = <Object>[];

      await runZonedGuarded(
        () async {
          final container = ProviderContainer(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              jellyApiProvider.overrideWith(() => _FakeJellyApi(fakeApi)),
            ],
          );

          final userA = _makeAccount(id: 'user-a', serverId: 'srv-1').copyWith(userSettings: UserSettings());
          final userB = _makeAccount(id: 'user-b', serverId: 'srv-2').copyWith(userSettings: UserSettings());

          final notifier = container.read(userProvider.notifier);
          notifier.userState = userA;

          // 1. Fire-and-forget edit followed by logout within 1s.
          notifier.setBackwardSpeed(15);
          final logoutPending = notifier.updateCustomConfig(UserSettings(skipBackDuration: const Duration(seconds: 20)));
          notifier.clear();
          expect(await logoutPending, isNull);

          // 2. Fire-and-forget edit followed by direct non-null user switch within 1s.
          notifier.userState = userA;
          notifier.setForwardSpeed(45);
          final switchPending =
              notifier.updateCustomConfig(UserSettings(skipForwardDuration: const Duration(seconds: 50)));
          notifier.userState = userB;
          expect(await switchPending, isNull);

          // 3. Fire-and-forget edit followed by container dispose within 1s.
          notifier.setBackwardSpeed(25);
          final disposePending =
              notifier.updateCustomConfig(UserSettings(skipBackDuration: const Duration(seconds: 30)));
          container.dispose();
          expect(await disposePending, isNull);

          // Wait past the 1s debounce window to ensure no delayed timer fires or throws.
          await Future<void>.delayed(const Duration(milliseconds: 1150));
        },
        (error, stack) {
          uncaughtErrors.add(error);
        },
      );

      expect(uncaughtErrors, isEmpty);
      expect(fakeApi.displayPreferencesPostCalls, equals(0));
    });
  });
}
