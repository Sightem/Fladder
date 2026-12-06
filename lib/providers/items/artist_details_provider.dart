import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:logging/logging.dart' as logging;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/album_model.dart';
import 'package:fladder/models/items/artist_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';

final artistDetailsProvider =
    StateNotifierProvider.autoDispose.family<ArtistDetailsNotifier, ArtistModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return ArtistDetailsNotifier(ref);
});

class ArtistDetailsNotifier extends StateNotifier<ArtistModel?> {
  ArtistDetailsNotifier(this.ref) : super(null);

  final Ref ref;
  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(ItemBaseModel item) async {
    final fetchId = ++_fetchId;
    if (item is ArtistModel) {
      state = state ?? item;
    }

    final response = await api.usersUserIdItemsItemIdGet(itemId: item.id);
    if (!mounted || fetchId != _fetchId) return null;
    if (!response.isSuccessful || response.body == null) {
      return response;
    }

    final apiState = response.body;
    if (apiState is! ArtistModel) return response;

    final current = state;
    state = apiState.copyWith(
      albums: current?.albums ?? apiState.albums,
      tracks: current?.tracks ?? apiState.tracks,
      similarArtists: current?.similarArtists ?? apiState.similarArtists,
      favoriteTracks: current?.favoriteTracks ?? apiState.favoriteTracks,
    );
    await fetchTracks(fetchId: fetchId);
    if (!mounted || fetchId != _fetchId) return response;
    await fetchAlbums(fetchId: fetchId);
    if (!mounted || fetchId != _fetchId) return response;
    await fetchSimilarArtists(fetchId: fetchId);
    if (!mounted || fetchId != _fetchId) return response;
    await fetchFavoriteTracks(fetchId: fetchId);
    return response;
  }

  Future<void> fetchAlbums({int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      final albums = (await ref.read(syncProvider.notifier).getChildren(current.id))
          .map((item) => item.itemModel)
          .whereType<AlbumModel>()
          .toList();
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      state = state?.copyWith(albums: albums);
      return;
    }

    try {
      final albums = await fetchArtistAlbums(current.id);
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;
      if (albums.isNotEmpty) {
        final tracksResponse = await api.itemsGet(
          parentId: current.id,
          includeItemTypes: [BaseItemKind.audio],
          enableUserData: true,
          recursive: true,
          fields: [ItemFields.candownload],
          limit: 10,
        );
        if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

        final downloadableAlbumIds = tracksResponse.body?.items
                .whereType<AudioModel>()
                .where((track) => track.canDownload == true)
                .map((track) => track.albumId ?? track.parentId)
                .toSet() ??
            {};

        state = state?.copyWith(
          albums: albums
              .map(
                (album) => album.copyWith(
                  canDownload: album.canDownload == true || downloadableAlbumIds.contains(album.id),
                ),
              )
              .toList(),
        );
      }
    } catch (error, stack) {
      log('Failed to fetch albums for artist ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }

  Future<void> fetchFavoriteTracks({int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      final syncedItem = await ref.read(syncProvider.notifier).getSyncedItem(current.id);
      if (!mounted || syncedItem == null || (fetchId != null && fetchId != _fetchId)) return;

      final favoriteTracks = (await ref.read(syncProvider.notifier).getNestedChildren(syncedItem))
          .map((item) => item.itemModel)
          .whereType<AudioModel>()
          .where((element) => element.userData.isFavourite == true)
          .toList();
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      state = state?.copyWith(favoriteTracks: favoriteTracks);
      return;
    }

    try {
      final response = await api.itemsGet(
        parentId: current.id,
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        recursive: true,
        isFavorite: true,
        sortBy: [
          ItemSortBy.isfavoriteorliked,
          ItemSortBy.sortname,
        ],
        fields: [
          ItemFields.candownload,
        ],
      );
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      final favoriteTracks = response.body?.items.whereType<AudioModel>().toList() ?? [];

      state = state?.copyWith(favoriteTracks: favoriteTracks);
    } catch (error, stack) {
      log('Failed to fetch favorite tracks for artist ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }

  Future<void> fetchTracks({int limit = 10, int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      final syncedItem = await ref.read(syncProvider.notifier).getSyncedItem(current.id);
      if (!mounted || syncedItem == null || (fetchId != null && fetchId != _fetchId)) return;

      final tracks = (await ref.read(syncProvider.notifier).getNestedChildren(syncedItem))
          .map((item) => item.itemModel)
          .whereType<AudioModel>()
          .take(limit)
          .toList();
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      state = state?.copyWith(tracks: tracks);
      return;
    }

    try {
      final tracks = await fetchArtistLatestTracks(api, current.id, limit: limit);
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;
      state = state?.copyWith(tracks: tracks);
    } catch (error, stack) {
      log('Failed to fetch tracks for artist ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }

  Future<List<AlbumModel>> fetchArtistAlbums(String artistId) async {
    final response = await api.itemsGet(
      parentId: artistId,
      includeItemTypes: [BaseItemKind.musicalbum],
      enableUserData: true,
      enableImages: true,
      imageTypeLimit: 1,
      fields: [
        ItemFields.primaryimageaspectratio,
        ItemFields.parentid,
      ],
      sortBy: [
        ItemSortBy.airtime,
        ItemSortBy.productionyear,
        ItemSortBy.premieredate,
        ItemSortBy.datecreated,
        ItemSortBy.sortname,
      ],
      sortOrder: [SortOrder.descending],
      limit: 100,
    );

    return response.body?.items.whereType<AlbumModel>().toList() ?? [];
  }

  Future<List<AudioModel>> fetchArtistLatestTracks(
    JellyService api,
    String artistId, {
    int limit = 10,
  }) async {
    final response = await api.itemsGet(
      parentId: artistId,
      includeItemTypes: [BaseItemKind.audio],
      enableUserData: true,
      enableImages: true,
      recursive: true,
      imageTypeLimit: 1,
      fields: [ItemFields.primaryimageaspectratio],
      sortBy: [
        ItemSortBy.airtime,
        ItemSortBy.playcount,
        ItemSortBy.productionyear,
        ItemSortBy.premieredate,
        ItemSortBy.datecreated,
        ItemSortBy.sortname,
      ],
      sortOrder: [SortOrder.descending],
      limit: limit,
    );
    if (response.body?.items.isEmpty == true) {
      final albums = await fetchArtistAlbums(artistId);
      if (albums.isEmpty) return [];

      final retryResponse = await api.itemsGet(
        albumIds: albums.map((album) => album.id).toList(),
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        enableImages: true,
        recursive: true,
        imageTypeLimit: 1,
        fields: [ItemFields.primaryimageaspectratio],
        sortBy: [
          ItemSortBy.productionyear,
          ItemSortBy.premieredate,
          ItemSortBy.datecreated,
          ItemSortBy.sortname,
        ],
        sortOrder: [SortOrder.descending],
        limit: limit,
      );
      return retryResponse.body?.items.whereType<AudioModel>().toList() ?? [];
    }

    return response.body?.items.whereType<AudioModel>().toList() ?? [];
  }

  Future<void> fetchSimilarArtists({int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      return;
    }

    try {
      final response = await api.itemsItemIdSimilarGet(itemId: current.id, limit: 12);
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;
      final related =
          response.body?.items?.map((item) => ItemBaseModel.fromBaseDto(item, ref)).whereType<ArtistModel>().toList();
      if (related != null) {
        state = state?.copyWith(similarArtists: related);
      }
    } catch (error, stack) {
      log('Failed to fetch similar artists for ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }
}
