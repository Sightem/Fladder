import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:logging/logging.dart' as logging;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/album_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';

final albumDetailsProvider =
    StateNotifierProvider.autoDispose.family<AlbumDetailsNotifier, AlbumModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return AlbumDetailsNotifier(ref);
});

class AlbumDetailsNotifier extends StateNotifier<AlbumModel?> {
  AlbumDetailsNotifier(this.ref) : super(null);

  final Ref ref;
  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(ItemBaseModel item) async {
    final fetchId = ++_fetchId;
    if (item is AlbumModel) {
      state = state ?? item;
    }

    final response = await api.usersUserIdItemsItemIdGet(itemId: item.id);
    if (!mounted || fetchId != _fetchId) return null;
    if (!response.isSuccessful || response.body == null) {
      return response;
    }

    final fetched = response.body;
    if (fetched is! AlbumModel) return response;

    state = fetched.copyWith(
      images: fetched.images ?? state?.images,
      artistIds: fetched.artistIds.isNotEmpty ? fetched.artistIds : state?.artistIds ?? const [],
      albumArtist: fetched.albumArtist.isNotEmpty ? fetched.albumArtist : state?.albumArtist ?? '',
      albumArtistIds: fetched.albumArtistIds.isNotEmpty ? fetched.albumArtistIds : state?.albumArtistIds ?? const [],
      tracks: state?.tracks ?? const [],
      relatedAlbums: state?.relatedAlbums ?? const [],
      relatedTracks: state?.relatedTracks ?? const [],
    );
    await fetchTracks(fetchId: fetchId);
    if (!mounted || fetchId != _fetchId) return response;
    await fetchArtistRelated(fetchId: fetchId);
    return response;
  }

  Future<void> fetchTracks({int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      final tracks = (await ref.read(syncProvider.notifier).getChildren(current.id))
          .map((item) => item.itemModel)
          .whereType<AudioModel>()
          .toList();
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;
      state = state?.copyWith(tracks: tracks);
      return;
    }

    try {
      final response = await api.itemsGet(
        parentId: current.id,
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        enableImages: true,
        imageTypeLimit: 1,
        fields: [
          ItemFields.primaryimageaspectratio,
          ItemFields.mediasourcecount,
          ItemFields.childcount,
        ],
        sortBy: [ItemSortBy.sortname, ItemSortBy.parentindexnumber],
        sortOrder: [SortOrder.ascending],
        limit: 100,
      );
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      final tracks = response.body?.items.whereType<AudioModel>().toList();
      if (tracks != null) {
        state = state?.copyWith(tracks: tracks);
      }
    } catch (error, stack) {
      log('Failed to fetch album tracks for ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }

  Future<void> fetchArtistRelated({int? fetchId}) async {
    final current = state;
    if (!mounted || current == null) return;
    if (ref.read(connectivityStatusProvider) == ConnectionState.offline) {
      final parentId = current.parentId;
      if (parentId == null) return;

      final albums = (await ref.read(syncProvider.notifier).getChildren(parentId))
          .map((item) => item.itemModel)
          .whereType<AlbumModel>()
          .where((album) => album.id != current.id)
          .toList();
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      state = state?.copyWith(relatedAlbums: albums);
      return;
    }

    try {
      final artistIds = <String>{
        ...current.albumArtistIds,
        ...current.artistIds,
      }.where((id) => id.isNotEmpty).toList();
      if (artistIds.isEmpty) return;

      final albumsResponse = await api.itemsGet(
        artistIds: artistIds,
        recursive: true,
        includeItemTypes: [BaseItemKind.musicalbum],
        enableUserData: true,
        enableImages: true,
        imageTypeLimit: 1,
        fields: [ItemFields.primaryimageaspectratio],
        sortBy: [ItemSortBy.sortname],
        sortOrder: [SortOrder.ascending],
        limit: 25,
      );
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      final relatedAlbums =
          albumsResponse.body?.items.whereType<AlbumModel>().where((album) => album.id != current.id).toList();

      final songsResponse = await api.itemsGet(
        artistIds: artistIds,
        recursive: true,
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        enableImages: true,
        imageTypeLimit: 1,
        fields: [ItemFields.primaryimageaspectratio],
        sortBy: [ItemSortBy.sortname],
        sortOrder: [SortOrder.ascending],
        limit: 25,
      );
      if (!mounted || (fetchId != null && fetchId != _fetchId)) return;

      final relatedTracks =
          songsResponse.body?.items.whereType<AudioModel>().where((track) => track.albumId != current.id).toList();

      final latest = state;
      if (latest != null && (relatedAlbums != null || relatedTracks != null)) {
        state = latest.copyWith(
          relatedAlbums: relatedAlbums ?? latest.relatedAlbums,
          relatedTracks: relatedTracks ?? latest.relatedTracks,
        );
      }
    } catch (error, stack) {
      log('Failed to fetch related album items for ${state?.id} due to $error',
          level: logging.Level.WARNING.value, error: error, stackTrace: stack);
    }
  }
}
