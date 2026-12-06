import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/models/credentials_model.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/book_viewer_provider.dart';
import 'package:fladder/providers/live_tv_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/book_viewer/book_viewer_controls.dart';

class _FakeJellyService extends JellyService {
  _FakeJellyService(super.ref, super.api);

  DateTime? lastMaxStartDate;
  DateTime? lastMinEndDate;
  bool throwOnPrograms = false;
  bool throwOnChannels = false;
  List<BaseItemDto> channelsToReturn = const [];
  final List<String?> stoppedPlaybackItemIds = [];

  @override
  Future<Response<dynamic>> sessionsPlayingStoppedPost({
    required PlaybackStopInfo? body,
  }) async {
    stoppedPlaybackItemIds.add(body?.itemId);
    return Response<dynamic>(http.Response('', 204), null);
  }

  @override
  Future<Response<String>> itemsItemIdDownloadGet({String? itemId}) async {
    return Response<String>(http.Response('', 404), '');
  }

  @override
  Future<Response<BaseItemDtoQueryResult>> liveTvChannelsGet({
    List<String>? channelIds,
    bool? enableImages,
    bool? enableUserData,
    List<ItemFields>? fields,
    int? limit,
    int? startIndex,
    bool? isFavorite,
    bool? isLiked,
    bool? isDisliked,
    bool? enableFavoriteSorting,
    List<ItemSortBy>? sortBy,
    List<SortOrder>? sortOrder,
    bool? addCurrentProgram,
  }) async {
    if (throwOnChannels) {
      throw Exception('network down');
    }
    return Response(
      http.Response('', 200),
      BaseItemDtoQueryResult(items: channelsToReturn, totalRecordCount: channelsToReturn.length),
    );
  }

  @override
  Future<Response<BaseItemDtoQueryResult>> liveTvChannelPrograms({
    List<String>? channelIds,
    DateTime? minStartDate,
    DateTime? maxStartDate,
    DateTime? minEndDate,
    DateTime? maxEndDate,
    bool? hasAired,
    bool? isAiring,
    bool? isMovie,
    bool? isSeries,
    bool? isNews,
    bool? isKids,
    bool? isSports,
    int? startIndex,
    int? limit,
    List<ItemSortBy>? sortBy,
    List<SortOrder>? sortOrder,
    List<String>? genres,
    List<String>? genreIds,
    bool? enableImages,
    int? imageTypeLimit,
    List<ImageType>? enableImageTypes,
    bool? enableUserData,
    String? seriesTimerId,
    String? librarySeriesId,
    List<ItemFields>? fields,
    bool? enableTotalRecordCount,
  }) async {
    lastMaxStartDate = maxStartDate;
    lastMinEndDate = minEndDate;
    if (throwOnPrograms) {
      throw Exception('epg failed');
    }
    return Response(
      http.Response('', 200),
      const BaseItemDtoQueryResult(items: [], totalRecordCount: 0),
    );
  }
}

ChannelModel _makeChannel(String id) {
  final now = DateTime.now();
  return ChannelModel(
    channelId: id,
    startDate: now,
    endDate: now,
    iCurrentProgram: null,
    name: 'Channel $id',
    id: id,
    overview: const OverviewModel(),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: null,
    primaryRatio: null,
    userData: const UserData(),
    canDownload: false,
    canDelete: false,
  );
}

void main() {
  group('Book Viewer Zip Slip protection', () {
    const baseDir = '/tmp/fladder_test_book/Pages';

    test('rejects path traversal, absolute paths, drive letters, and null bytes', () {
      const maliciousEntries = [
        '',
        '../evil.jpg',
        '../../etc/passwd.jpg',
        'nested/../../escape.png',
        '/etc/passwd.jpg',
        r'..\evil.jpg',
        r'a\..\..\evil.jpg',
        'C:evil.jpg',
        'C:/evil.jpg',
        'page1.jpg\x00.png',
        '.',
        '..',
      ];

      for (final entry in maliciousEntries) {
        expect(
          resolveSafeArchiveEntryPath(baseDir, entry),
          isNull,
          reason: 'Expected "$entry" to be rejected',
        );
      }
    });

    test('accepts legitimate nested image paths staying inside baseDir', () {
      final simple = resolveSafeArchiveEntryPath(baseDir, '001.jpg');
      expect(simple, equals(p.canonicalize(p.join(baseDir, '001.jpg'))));

      final nested = resolveSafeArchiveEntryPath(baseDir, 'Chapter 1/page_02.webp');
      expect(nested, equals(p.canonicalize(p.join(baseDir, 'Chapter 1', 'page_02.webp'))));

      final normalizedInside = resolveSafeArchiveEntryPath(baseDir, 'Chapter 1/sub/../page_03.png');
      expect(normalizedInside, equals(p.canonicalize(p.join(baseDir, 'Chapter 1', 'page_03.png'))));
    });

    test('sanitizeBookDirectoryName strips traversal characters', () {
      expect(sanitizeBookDirectoryName('../escape/id'), equals('.._escape_id'));
      expect(sanitizeBookDirectoryName('..'), equals('book'));
      expect(sanitizeBookDirectoryName('.'), equals('book'));
      expect(sanitizeBookDirectoryName(''), equals('book'));
      expect(sanitizeBookDirectoryName(null), equals('book'));
      expect(sanitizeBookDirectoryName('abc-123_def'), equals('abc-123_def'));
    });

    test('BookViewController notifies listeners and disposes cleanly', () {
      final controller = BookViewController();
      var observed = true;
      void listener() => observed = controller.visibilityChanged.value;
      controller.visibilityChanged.addListener(listener);
      controller.toggleControls(value: false);
      expect(observed, isFalse);
      controller.visibilityChanged.removeListener(listener);
      controller.dispose();
    });
  });

  group('BookViewerNotifier lifecycle & account isolation', () {
    BookModel makeBook(String id) => BookModel(
          name: 'Book $id',
          parentName: '',
          id: id,
          overview: const OverviewModel(),
          parentId: null,
          playlistId: null,
          images: null,
          childCount: null,
          primaryRatio: null,
          userData: const UserData(),
          canDownload: false,
          canDelete: false,
        );

    AccountModel makeAccount(String id, String url) => AccountModel(
          name: 'User $id',
          id: id,
          avatar: '',
          lastUsed: DateTime(2026),
          credentials: CredentialsModel.createNewCredentials().copyWith(url: url),
        );

    test('stopPlayback resets state so subsequent fetchBook does not double-report', () async {
      late _FakeJellyService fakeApi;
      final testUser = _SwitchableTestUser(makeAccount('u1', 'https://server-a.example'));
      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(() => testUser),
          jellyApiProvider.overrideWith(() => _TestJellyApi((ref) {
                fakeApi = _FakeJellyService(ref, JellyfinOpenApi.create());
                return fakeApi;
              })),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(bookViewerProvider.notifier);
      notifier.setBook(makeBook('book-a'));
      await notifier.stopPlayback();

      expect(container.read(bookViewerProvider).book, isNull);
      expect(container.read(bookViewerProvider).pages, isEmpty);
      expect(fakeApi.stoppedPlaybackItemIds, equals(['book-a']));

      await notifier.fetchBook(makeBook('book-b'));
      // Should NOT have reported book-a a second time.
      expect(fakeApi.stoppedPlaybackItemIds, equals(['book-a']));
    });

    test('switching user/server resets bookViewerProvider so User B never stops User A book', () async {
      late _FakeJellyService fakeApi;
      final testUser = _SwitchableTestUser(makeAccount('u1', 'https://server-a.example'));
      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(() => testUser),
          jellyApiProvider.overrideWith(() => _TestJellyApi((ref) {
                fakeApi = _FakeJellyService(ref, JellyfinOpenApi.create());
                return fakeApi;
              })),
        ],
      );
      addTearDown(container.dispose);

      container.read(bookViewerProvider.notifier).setBook(makeBook('user-a-book'));
      expect(container.read(bookViewerProvider).book?.id, equals('user-a-book'));

      // Switch to User B on Server B without stopPlayback having been called.
      testUser.setAccount(makeAccount('u2', 'https://server-b.example'));

      expect(container.read(bookViewerProvider).book, isNull);
      expect(container.read(bookViewerProvider).pages, isEmpty);

      await container.read(bookViewerProvider.notifier).fetchBook(makeBook('user-b-book'));
      expect(fakeApi.stoppedPlaybackItemIds, isEmpty);
    });
  });

  group('LiveTv provider EPG window & error resilience', () {
    late ProviderContainer container;
    late _FakeJellyService fakeApi;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          userProvider.overrideWith(_TestUser.new),
          jellyApiProvider.overrideWith(() => _TestJellyApi((ref) {
                fakeApi = _FakeJellyService(ref, JellyfinOpenApi.create());
                return fakeApi;
              })),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('fetchProgramsForChannel queries full 16h state window instead of 2h channel defaults', () async {
      // Trigger provider build & allow initial microtask fetchDashboard to settle.
      final initialState = container.read(liveTvProvider);
      await Future<void>.delayed(Duration.zero);

      final channel = _makeChannel('ch-1');
      await container.read(liveTvProvider.notifier).fetchProgramsForChannel(channel);

      expect(fakeApi.lastMinEndDate, isNotNull);
      expect(fakeApi.lastMaxStartDate, isNotNull);

      final queriedSpan = fakeApi.lastMaxStartDate!.difference(fakeApi.lastMinEndDate!);
      // State window is 16h + 2h buffer = 18h (definitely >> the old 2h bug).
      expect(queriedSpan.inHours, greaterThanOrEqualTo(16));
      expect(initialState.endDate.difference(initialState.startDate).inHours, equals(16));
    });

    test('fetchPrograms clears loadingChannelIds in finally when API throws', () async {
      container.read(liveTvProvider);
      await Future<void>.delayed(Duration.zero);

      fakeApi.channelsToReturn = [const BaseItemDto(id: 'ch-err', name: 'Broken Channel')];
      await container.read(liveTvProvider.notifier).fetchDashboard();

      fakeApi.throwOnPrograms = true;
      final channel = container.read(liveTvProvider).channels.first;
      final programs = await container.read(liveTvProvider.notifier).fetchPrograms(channel);

      expect(programs, isEmpty);
      final afterState = container.read(liveTvProvider);
      expect(afterState.loadingChannelIds.contains('ch-err'), isFalse);
      expect(afterState.loadedChannelIds.contains('ch-err'), isFalse);

      // Subsequent retry succeeds instead of being permanently locked.
      fakeApi.throwOnPrograms = false;
      await container.read(liveTvProvider.notifier).fetchPrograms(channel);
      expect(container.read(liveTvProvider).loadedChannelIds.contains('ch-err'), isTrue);
    });

    test('fetchDashboard marks hasLoadedDashboard true even when API throws', () async {
      container.read(liveTvProvider);
      await Future<void>.delayed(Duration.zero);

      fakeApi.throwOnChannels = true;
      await container.read(liveTvProvider.notifier).fetchDashboard();
      expect(container.read(liveTvProvider.notifier).hasLoadedDashboard, isTrue);
    });
  });
}

class _TestUser extends User {
  @override
  AccountModel? build() => null;
}

class _SwitchableTestUser extends User {
  _SwitchableTestUser(this._initial);
  final AccountModel? _initial;

  @override
  AccountModel? build() => _initial;

  void setAccount(AccountModel? account) => state = account;
}

class _TestJellyApi extends JellyApi {
  final JellyService Function(Ref ref) factory;
  _TestJellyApi(this.factory);

  @override
  JellyService build() => factory(ref);
}
