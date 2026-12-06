import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/localization_delegates.dart';
import 'package:fladder/models/account_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/items/playlist_model.dart';
import 'package:fladder/models/library_filter_model.dart';
import 'package:fladder/models/library_search/library_search_model.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/favourites_provider.dart';
import 'package:fladder/providers/jellyfin_websocket_provider.dart';
import 'package:fladder/providers/library_search_provider.dart';
import 'package:fladder/providers/music_dashboard_provider.dart';
import 'package:fladder/providers/playlist_provider.dart';
import 'package:fladder/providers/search_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/settings/client_settings_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/collections/add_to_collection.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout_model.dart';
import 'package:fladder/util/focus_provider.dart';
import 'package:fladder/util/poster_defaults.dart';

class _ItemsGetCall {
  final String? parentId;
  final String? searchTerm;
  final bool? isPlayed;
  final bool? isFavorite;
  final List<BaseItemKind>? includeItemTypes;
  final int? startIndex;
  final int? limit;
  final List<String>? ids;

  const _ItemsGetCall({
    this.parentId,
    this.searchTerm,
    this.isPlayed,
    this.isFavorite,
    this.includeItemTypes,
    this.startIndex,
    this.limit,
    this.ids,
  });
}

class _FakeJellyService extends JellyService {
  _FakeJellyService(super.ref, super.api);

  final List<_ItemsGetCall> itemsGetCalls = [];
  final List<({String? collectionId, List<String>? ids})> collectionPostCalls = [];
  final List<({String? collectionId, List<String>? ids})> collectionDeleteCalls = [];
  final List<({String? playlistId, List<String>? entryIds})> playlistDeleteCalls = [];
  int playlistItemsGetCount = 0;

  Future<Response<ServerQueryResult>> Function(_ItemsGetCall call)? onItemsGet;
  Future<Response<List<ItemBaseModel>>> Function()? onPersonsGet;
  Future<Response<BaseItemDtoQueryResult>> Function()? onViewsGet;
  Future<Response<BaseItemDtoQueryResult>> Function(String? parentId, List<BaseItemKind>? includeItemTypes)?
      onUsersItemsGet;
  Future<Response<ServerQueryResult>> Function(String? playlistId)? onPlaylistItemsGet;

  @override
  Future<Response<ServerQueryResult>> itemsGet({
    String? maxOfficialRating,
    bool? hasThemeSong,
    bool? hasThemeVideo,
    bool? hasSubtitles,
    bool? hasSpecialFeature,
    bool? hasTrailer,
    String? adjacentTo,
    int? parentIndexNumber,
    bool? hasParentalRating,
    bool? isHd,
    bool? is4K,
    List<LocationType>? locationTypes,
    List<LocationType>? excludeLocationTypes,
    bool? isMissing,
    bool? isUnaired,
    num? minCommunityRating,
    num? minCriticRating,
    DateTime? minPremiereDate,
    DateTime? minDateLastSaved,
    DateTime? minDateLastSavedForUser,
    DateTime? maxPremiereDate,
    bool? hasOverview,
    bool? hasImdbId,
    bool? hasTmdbId,
    bool? hasTvdbId,
    bool? isMovie,
    bool? isSeries,
    bool? isNews,
    bool? isKids,
    bool? isSports,
    List<String>? excludeItemIds,
    int? startIndex,
    int? limit,
    bool? recursive,
    String? searchTerm,
    List<SortOrder>? sortOrder,
    String? parentId,
    List<ItemFields>? fields,
    List<BaseItemKind>? excludeItemTypes,
    List<BaseItemKind>? includeItemTypes,
    List<ItemFilter>? filters,
    bool? isFavorite,
    List<MediaType>? mediaTypes,
    List<ImageType>? imageTypes,
    List<ItemSortBy>? sortBy,
    bool? isPlayed,
    List<String>? genres,
    List<String>? officialRatings,
    List<String>? tags,
    List<int>? years,
    bool? enableUserData,
    int? imageTypeLimit,
    List<ImageType>? enableImageTypes,
    String? person,
    List<String>? personIds,
    List<String>? personTypes,
    List<String>? studios,
    List<String>? artists,
    List<String>? excludeArtistIds,
    List<String>? artistIds,
    List<String>? albumArtistIds,
    List<String>? contributingArtistIds,
    List<String>? albums,
    List<String>? albumIds,
    List<String>? ids,
    List<VideoType>? videoTypes,
    String? minOfficialRating,
    bool? isLocked,
    bool? isPlaceHolder,
    bool? hasOfficialRating,
    bool? collapseBoxSetItems,
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
    bool? is3D,
    List<SeriesStatus>? seriesStatus,
    String? nameStartsWithOrGreater,
    String? nameStartsWith,
    String? nameLessThan,
    List<String>? studioIds,
    List<String>? genreIds,
    bool? enableTotalRecordCount,
    bool? enableImages,
  }) async {
    final call = _ItemsGetCall(
      parentId: parentId,
      searchTerm: searchTerm,
      isPlayed: isPlayed,
      isFavorite: isFavorite,
      includeItemTypes: includeItemTypes,
      startIndex: startIndex,
      limit: limit,
      ids: ids,
    );
    itemsGetCalls.add(call);
    if (onItemsGet != null) {
      return onItemsGet!(call);
    }
    return Response(
      http.Response('', 200),
      ServerQueryResult(items: const [], totalRecordCount: 0, startIndex: 0),
    );
  }

  @override
  Future<Response<List<ItemBaseModel>>> personsGet({
    String? searchTerm,
    int? limit,
    bool? isFavorite,
  }) async {
    if (onPersonsGet != null) {
      return onPersonsGet!();
    }
    return Response(http.Response('', 200), const []);
  }

  @override
  Future<Response<BaseItemDtoQueryResult>> usersUserIdViewsGet({
    bool? includeExternalContent,
    List<CollectionType>? presetViews,
    bool? includeHidden,
  }) async {
    if (onViewsGet != null) {
      return onViewsGet!();
    }
    return Response(
      http.Response('', 200),
      const BaseItemDtoQueryResult(items: [], totalRecordCount: 0),
    );
  }

  @override
  Future<Response<BaseItemDtoQueryResult>> usersUserIdItemsGet({
    String? parentId,
    List<ItemSortBy>? sortBy,
    List<SortOrder>? sortOrder,
    int? limit,
    bool? recursive,
    List<BaseItemKind>? includeItemTypes,
  }) async {
    if (onUsersItemsGet != null) {
      return onUsersItemsGet!(parentId, includeItemTypes);
    }
    return Response(
      http.Response('', 200),
      const BaseItemDtoQueryResult(items: [], totalRecordCount: 0),
    );
  }

  @override
  Future<Response> collectionsCollectionIdItemsPost({
    required String? collectionId,
    required List<String>? ids,
  }) async {
    collectionPostCalls.add((collectionId: collectionId, ids: ids));
    return Response(http.Response('', 204), null);
  }

  @override
  Future<Response> collectionsCollectionIdItemsDelete({
    required String? collectionId,
    required List<String>? ids,
  }) async {
    collectionDeleteCalls.add((collectionId: collectionId, ids: ids));
    return Response(http.Response('', 204), null);
  }

  @override
  Future<Response<ServerQueryResult>> playlistsPlaylistIdItemsGet({
    required String? playlistId,
    int? startIndex,
    int? limit,
    List<ItemFields>? fields,
    bool? enableImages,
    bool? enableUserData,
    int? imageTypeLimit,
    List<ImageType>? enableImageTypes,
  }) async {
    playlistItemsGetCount++;
    if (onPlaylistItemsGet != null) {
      return onPlaylistItemsGet!(playlistId);
    }
    return Response(
      http.Response('', 200),
      ServerQueryResult(items: const [], totalRecordCount: 0, startIndex: 0),
    );
  }

  @override
  Future<Response> playlistsPlaylistIdItemsDelete({
    required String? playlistId,
    List<String>? entryIds,
  }) async {
    playlistDeleteCalls.add((playlistId: playlistId, entryIds: entryIds));
    return Response(http.Response('', 204), null);
  }
}

class _TestUser extends User {
  @override
  AccountModel? build() => null;
}

class _TestJellyApi extends JellyApi {
  final JellyService Function(Ref ref) factory;
  _TestJellyApi(this.factory);

  @override
  JellyService build() => factory(ref);
}

class _FakeClientSettings extends ClientSettingsNotifier {
  _FakeClientSettings(super.ref);
}

MovieModel _movie(String id, {String name = 'Movie', String? playlistId}) {
  return MovieModel.fromBaseDto(
    BaseItemDto(
      id: id,
      name: name,
      type: BaseItemKind.movie,
      playlistItemId: playlistId,
    ),
    null,
  );
}

AudioModel _audio(String id, {String name = 'Track', String? playlistId}) {
  return AudioModel.fromBaseDto(
    BaseItemDto(
      id: id,
      name: name,
      type: BaseItemKind.audio,
      playlistItemId: playlistId,
    ),
    null,
  );
}

PlaylistModel _playlist(String id, {String name = 'My Playlist'}) {
  return PlaylistModel(
    name: name,
    id: id,
    overview: const OverviewModel(),
    parentId: null,
    playlistId: null,
    images: null,
    childCount: 1,
    primaryRatio: 1.0,
    userData: const UserData(),
    canDownload: false,
    canDelete: false,
  );
}

ViewModel _view(String id, {String name = 'Movies', CollectionType type = CollectionType.movies}) {
  return ViewModel(
    name: name,
    id: id,
    serverId: 'srv-1',
    dateCreated: DateTime(2025, 1, 1),
    canDelete: false,
    canDownload: false,
    parentId: '',
    collectionType: type,
    playAccess: PlayAccess.full,
    imageData: null,
    childCount: 0,
    path: '/movies',
    recentlyAdded: const [],
  );
}

ProviderContainer _createContainer({
  required void Function(_FakeJellyService fake) configureFake,
}) {
  final container = ProviderContainer(
    overrides: [
      userProvider.overrideWith(_TestUser.new),
      jellyApiProvider.overrideWith(
        () => _TestJellyApi((ref) {
          final fakeService = _FakeJellyService(ref, JellyfinOpenApi.create());
          configureFake(fakeService);
          return fakeService;
        }),
      ),
      clientSettingsProvider.overrideWith((ref) => _FakeClientSettings(ref)),
      jellyfinWebSocketProvider.overrideWith((ref) => const Stream<JellyfinWebSocketEvent>.empty()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('LibrarySearchNotifier', () {
    test('removeFromPosters works on Freezed unmodifiable list and clears removed items from selection', () {
      final container = _createContainer(configureFake: (_) {});
      const key = Key('test-remove-posters');
      final notifier = container.read(librarySearchProvider(key).notifier);

      final m1 = _movie('m1', name: 'One');
      final m2 = _movie('m2', name: 'Two');
      final m3 = _movie('m3', name: 'Three');

      notifier.state = LibrarySearchModel(
        posters: [m1, m2, m3],
        selectedPosters: [m1, m2],
      );

      expect(() => notifier.removeFromPosters(['m2']), returnsNormally);

      final updated = container.read(librarySearchProvider(key));
      expect(updated.posters.map((e) => e.id).toList(), equals(['m1', 'm3']));
      expect(updated.selectedPosters.map((e) => e.id).toList(), equals(['m1']));
    });

    test('updateItem does not throw RangeError when item is absent', () {
      final container = _createContainer(configureFake: (_) {});
      const key = Key('test-update-item');
      final notifier = container.read(librarySearchProvider(key).notifier);

      final m1 = _movie('m1', name: 'Original');
      notifier.state = LibrarySearchModel(posters: [m1]);

      expect(() => notifier.updateItem(_movie('missing')), returnsNormally);
      expect(container.read(librarySearchProvider(key)).posters.single.name, equals('Original'));

      notifier.updateItem(_movie('m1', name: 'Renamed'));
      expect(container.read(librarySearchProvider(key)).posters.single.name, equals('Renamed'));
    });

    test('loadMore terminates pagination on zero-item response even when totalRecordCount > 0', () async {
      late _FakeJellyService fake;
      final container = _createContainer(configureFake: (service) {
        fake = service;
        service.onItemsGet = (_) async => Response(
              http.Response('', 200),
              ServerQueryResult(items: const [], totalRecordCount: 42, startIndex: 0),
            );
      });

      const key = Key('test-zero-items');
      final notifier = container.read(librarySearchProvider(key).notifier);
      final view = _view('lib-movies');
      notifier.state = LibrarySearchModel(views: {view: true});

      await notifier.loadMore();

      final afterFirst = container.read(librarySearchProvider(key));
      expect(afterFirst.loading, isFalse);
      expect(afterFirst.allDoneFetching, isTrue);
      expect(fake.itemsGetCalls.length, equals(1));

      // Calling loadMore again must NOT trigger another API call.
      await notifier.loadMore();
      expect(fake.itemsGetCalls.length, equals(1));
    });

    test('loadMore terminates pagination for global search (!views.hasEnabled)', () async {
      late _FakeJellyService fake;
      final container = _createContainer(configureFake: (service) {
        fake = service;
        service.onItemsGet = (_) async => Response(
              http.Response('', 200),
              ServerQueryResult(items: [_movie('m1')], totalRecordCount: 1, startIndex: 0),
            );
      });

      const key = Key('test-global-search');
      final notifier = container.read(librarySearchProvider(key).notifier);
      notifier.state = const LibrarySearchModel(
        filters: LibraryFilterModel(searchQuery: 'matrix'),
      );

      await notifier.loadMore();

      final state = container.read(librarySearchProvider(key));
      expect(state.posters.map((e) => e.id).toList(), equals(['m1']));
      expect(state.allDoneFetching, isTrue);
      expect(fake.itemsGetCalls.length, equals(1));

      await notifier.loadMore();
      expect(fake.itemsGetCalls.length, equals(1));
    });

    test('handleFolderLoading uses playlistsPlaylistIdItemsGet for PlaylistModel folders', () async {
      late _FakeJellyService fake;
      final container = _createContainer(configureFake: (service) {
        fake = service;
        service.onPlaylistItemsGet = (_) async => Response(
              http.Response('', 200),
              ServerQueryResult(
                items: [_audio('track-1', playlistId: 'entry-99')],
                totalRecordCount: 1,
                startIndex: 0,
              ),
            );
      });

      const key = Key('test-playlist-folder');
      final notifier = container.read(librarySearchProvider(key).notifier);
      final pl = _playlist('pl-1');
      notifier.state = LibrarySearchModel(folderOverwrite: {pl: true});

      await notifier.loadMore();

      expect(fake.playlistItemsGetCount, equals(1));
      expect(fake.itemsGetCalls, isEmpty);
      final loaded = container.read(librarySearchProvider(key));
      expect(loaded.posters.single.playlistId, equals('entry-99'));

      notifier.toggleSelection(loaded.posters.single);
      await notifier.removeSelectedFromPlaylist();

      expect(fake.playlistDeleteCalls.length, equals(1));
      expect(fake.playlistDeleteCalls.single.playlistId, equals('pl-1'));
      expect(fake.playlistDeleteCalls.single.entryIds, equals(['entry-99']));
      expect(container.read(librarySearchProvider(key)).posters, isEmpty);
      expect(container.read(librarySearchProvider(key)).selectedPosters, isEmpty);
    });

    test('setYearsRange handles open upper/lower bounds and clears when both null', () {
      final container = _createContainer(configureFake: (_) {});
      const key = Key('test-years-range');
      final notifier = container.read(librarySearchProvider(key).notifier);
      notifier.state = const LibrarySearchModel(
        filters: LibraryFilterModel(
          years: {2018: false, 2020: false, 2022: false, 2024: false},
        ),
      );

      notifier.setYearsRange(2020, null);
      expect(
        container.read(librarySearchProvider(key)).filters.years,
        equals({2018: false, 2020: true, 2022: true, 2024: true}),
      );

      notifier.setYearsRange(null, 2020);
      expect(
        container.read(librarySearchProvider(key)).filters.years,
        equals({2018: true, 2020: true, 2022: false, 2024: false}),
      );

      notifier.setYearsRange(null, null);
      expect(
        container.read(librarySearchProvider(key)).filters.years,
        equals({2018: false, 2020: false, 2022: false, 2024: false}),
      );
    });
  });

  group('FavouritesNotifier', () {
    test('concurrent fetchFavourites call does not prematurely clear loading state', () async {
      final gate = Completer<void>();
      final container = _createContainer(configureFake: (service) {
        service.onItemsGet = (call) async {
          await gate.future;
          if (call.includeItemTypes?.contains(BaseItemKind.movie) == true) {
            return Response(
              http.Response('', 200),
              ServerQueryResult(items: [_movie('fav-1', name: 'Fav Movie')], totalRecordCount: 1, startIndex: 0),
            );
          }
          return Response(
            http.Response('', 200),
            ServerQueryResult(items: const [], totalRecordCount: 0, startIndex: 0),
          );
        };
      });

      final notifier = container.read(favouritesProvider.notifier);

      final firstFetch = notifier.fetchFavourites();
      expect(container.read(favouritesProvider).loading, isTrue);

      // Concurrent call returns early and MUST NOT flip loading to false.
      await notifier.fetchFavourites();
      expect(container.read(favouritesProvider).loading, isTrue);

      gate.complete();
      await firstFetch;

      final finalState = container.read(favouritesProvider);
      expect(finalState.loading, isFalse);
      expect(
        finalState.favourites.values.expand((e) => e).map((e) => e.id).toList(),
        equals(['fav-1']),
      );
    });
  });

  group('MusicDashboardNotifier', () {
    test('fetchTrackQueue(recentlyFavorited) sends isPlayed: null and isFavorite: true', () async {
      late _FakeJellyService fake;
      final container = _createContainer(configureFake: (service) {
        fake = service;
        service.onItemsGet = (_) async => Response(
              http.Response('', 200),
              ServerQueryResult(items: [_audio('song-1')], totalRecordCount: 1, startIndex: 0),
            );
      });

      final notifier = container.read(musicDashboardProvider.notifier);

      await notifier.fetchTrackQueue(section: MusicTrackSection.recentlyFavorited);
      expect(fake.itemsGetCalls.last.isPlayed, isNull);
      expect(fake.itemsGetCalls.last.isFavorite, isTrue);

      await notifier.fetchTrackQueue(section: MusicTrackSection.recentlyPlayed);
      expect(fake.itemsGetCalls.last.isPlayed, isTrue);
      expect(fake.itemsGetCalls.last.isFavorite, isNull);

      await notifier.fetchTrackQueue(section: MusicTrackSection.recentlyAdded);
      expect(fake.itemsGetCalls.last.isPlayed, isNull);
      expect(fake.itemsGetCalls.last.isFavorite, isNull);
    });
  });

  group('SearchNotifier', () {
    test('rejects stale out-of-order response and clears results on empty query', () async {
      final slowOldCompleter = Completer<Response<ServerQueryResult>>();
      final fastNewCompleter = Completer<Response<ServerQueryResult>>();

      final container = _createContainer(configureFake: (service) {
        service.onItemsGet = (call) {
          if (call.searchTerm == 'old') {
            return slowOldCompleter.future;
          }
          return fastNewCompleter.future;
        };
      });

      final notifier = container.read(searchProvider.notifier);

      notifier.setQuery('old');
      final oldFuture = notifier.searchQuery();
      expect(container.read(searchProvider).loading, isTrue);

      notifier.setQuery('new');
      final newFuture = notifier.searchQuery();

      // Complete newer query first.
      fastNewCompleter.complete(
        Response(
          http.Response('', 200),
          ServerQueryResult(items: [_movie('new-1', name: 'New Result')], totalRecordCount: 1, startIndex: 0),
        ),
      );
      await newFuture;

      expect(container.read(searchProvider).loading, isFalse);
      expect(
        container.read(searchProvider).results.values.expand((e) => e).map((e) => e.id).toList(),
        equals(['new-1']),
      );

      // Complete stale older query afterwards: must NOT overwrite newer results!
      slowOldCompleter.complete(
        Response(
          http.Response('', 200),
          ServerQueryResult(items: [_movie('old-1', name: 'Old Result')], totalRecordCount: 1, startIndex: 0),
        ),
      );
      await oldFuture;

      expect(
        container.read(searchProvider).results.values.expand((e) => e).map((e) => e.id).toList(),
        equals(['new-1']),
      );

      // Empty query clears previous results.
      notifier.setQuery('');
      await notifier.searchQuery();
      final cleared = container.read(searchProvider);
      expect(cleared.results, isEmpty);
      expect(cleared.resultCount, equals(0));
      expect(cleared.loading, isFalse);
    });
  });

  group('PlaylistNotifier', () {
    test('removeFromPlaylist sends PlaylistItemId as entryIds instead of media id', () async {
      late _FakeJellyService fake;
      final container = _createContainer(configureFake: (service) {
        fake = service;
        service.onUsersItemsGet = (parentId, includeItemTypes) async => Response(
              http.Response('', 200),
              const BaseItemDtoQueryResult(
                items: [BaseItemDto(id: 'pl-1', name: 'Road Trip', type: BaseItemKind.playlist)],
                totalRecordCount: 1,
              ),
            );
        service.onPlaylistItemsGet = (_) async => Response(
              http.Response('', 200),
              ServerQueryResult(
                items: [_audio('media-1', playlistId: 'entry-42')],
                totalRecordCount: 1,
                startIndex: 0,
              ),
            );
      });

      final notifier = container.read(playlistProvider.notifier);
      final trackWithoutEntryId = _audio('media-1', playlistId: null);
      await notifier.setItems([trackWithoutEntryId]);

      final playlist = container.read(playlistProvider).collections.keys.single;
      expect(container.read(playlistProvider).collections[playlist], isTrue);

      await notifier.removeFromPlaylist(playlist: playlist);

      expect(fake.playlistDeleteCalls.length, equals(1));
      expect(fake.playlistDeleteCalls.single.playlistId, equals('pl-1'));
      expect(fake.playlistDeleteCalls.single.entryIds, equals(['entry-42']));
    });
  });

  group('AddToCollection checkbox direction', () {
    testWidgets('checking unchecked box adds to collection and unchecking checked box removes', (tester) async {
      late _FakeJellyService fake;
      var inCollection = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userProvider.overrideWith(_TestUser.new),
            jellyApiProvider.overrideWith(
              () => _TestJellyApi((ref) {
                fake = _FakeJellyService(ref, JellyfinOpenApi.create());
                fake.onUsersItemsGet = (parentId, includeItemTypes) async {
                  if (includeItemTypes?.contains(BaseItemKind.boxset) == true) {
                    return Response(
                      http.Response('', 200),
                      const BaseItemDtoQueryResult(
                        items: [BaseItemDto(id: 'col-1', name: 'Sci-Fi Classics', type: BaseItemKind.boxset)],
                        totalRecordCount: 1,
                      ),
                    );
                  }
                  return Response(
                    http.Response('', 200),
                    BaseItemDtoQueryResult(
                      items: inCollection ? const [BaseItemDto(id: 'movie-1', name: 'Dune')] : const [],
                      totalRecordCount: inCollection ? 1 : 0,
                    ),
                  );
                };
                return fake;
              }),
            ),
          ],
          child: AdaptiveLayout(
            data: const AdaptiveLayoutModel(
              viewSize: ViewSize.phone,
              layoutMode: LayoutMode.single,
              inputDevice: InputDevice.touch,
              platform: TargetPlatform.android,
              isDesktop: false,
              posterDefaults: PosterDefaults(size: 100, ratio: 1),
              controller: {},
              sideBarWidth: 0,
              topBarHeight: 0,
              statusBarHeight: 0,
            ),
            child: MaterialApp(
              localizationsDelegates: FladderLocalizations.localizationsDelegates,
              home: Scaffold(
                body: AddToCollection(items: [_movie('movie-1', name: 'Dune')]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final checkboxFinder = find.byType(Checkbox);
      expect(checkboxFinder, findsOneWidget);
      expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

      // 1) Checkbox.onChanged(true) on unchecked box MUST ADD (POST), not DELETE.
      inCollection = true;
      tester.widget<Checkbox>(checkboxFinder).onChanged!(true);
      await tester.pumpAndSettle();

      expect(fake.collectionPostCalls.length, equals(1));
      expect(fake.collectionPostCalls.single.collectionId, equals('col-1'));
      expect(fake.collectionPostCalls.single.ids, equals(['movie-1']));
      expect(fake.collectionDeleteCalls, isEmpty);
      expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);

      // 2) Checkbox.onChanged(false) on checked box MUST REMOVE (DELETE), not POST.
      inCollection = false;
      tester.widget<Checkbox>(checkboxFinder).onChanged!(false);
      await tester.pumpAndSettle();

      expect(fake.collectionDeleteCalls.length, equals(1));
      expect(fake.collectionDeleteCalls.single.collectionId, equals('col-1'));
      expect(fake.collectionDeleteCalls.single.ids, equals(['movie-1']));
      expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

      // 3) Tapping the row (FocusButton.onTap) toggles unchecked -> ADD and checked -> REMOVE.
      final rowButtonFinder = find.ancestor(of: find.text('Sci-Fi Classics'), matching: find.byType(FocusButton));
      inCollection = true;
      await tester.tap(rowButtonFinder);
      await tester.pumpAndSettle();
      expect(fake.collectionPostCalls.length, equals(2));
      expect(tester.widget<Checkbox>(checkboxFinder).value, isTrue);

      inCollection = false;
      await tester.tap(rowButtonFinder);
      await tester.pumpAndSettle();
      expect(fake.collectionDeleteCalls.length, equals(2));
      expect(tester.widget<Checkbox>(checkboxFinder).value, isFalse);

      // Let FladderSnack auto-dismiss timers complete before test teardown.
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });
  });
}
