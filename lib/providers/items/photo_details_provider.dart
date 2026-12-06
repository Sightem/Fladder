import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/photos_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

final photoDetailsProvider =
    StateNotifierProvider.autoDispose.family<PhotoDetailsNotifier, PhotoAlbumModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return PhotoDetailsNotifier(ref);
});

class PhotoDetailsNotifier extends StateNotifier<PhotoAlbumModel?> {
  PhotoDetailsNotifier(this.ref) : super(null);

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(ItemBaseModel item) async {
    final fetchId = ++_fetchId;
    String? albumId;
    if (item is PhotoModel) {
      albumId = item.albumId ?? item.parentId;
    } else if (item is PhotoAlbumModel) {
      albumId = item.id;
    } else {
      albumId = item.id;
    }
    if (albumId == null || albumId.isEmpty) return null;

    final albumData = await api.usersUserIdItemsItemIdGet(itemId: albumId);
    if (!mounted || fetchId != _fetchId) return null;
    final fetched = albumData.body;
    if (fetched == null) return albumData;

    PhotoAlbumModel newState = fetched is PhotoAlbumModel
        ? fetched
        : PhotoAlbumModel(
            photos: const [],
            name: fetched.name,
            id: fetched.id,
            overview: fetched.overview,
            parentId: fetched.parentId,
            playlistId: fetched.playlistId,
            images: fetched.images,
            childCount: fetched.childCount,
            primaryRatio: fetched.primaryRatio,
            userData: fetched.userData,
            canDelete: fetched.canDelete,
            canDownload: fetched.canDownload,
            jellyType: fetched.jellyType,
          );

    final response = await api.itemsGet(
      parentId: albumId,
      fields: [ItemFields.primaryimageaspectratio],
      sortBy: [ItemSortBy.sortname],
      includeItemTypes: [
        BaseItemKind.folder,
        BaseItemKind.photoalbum,
        BaseItemKind.photo,
        BaseItemKind.video,
      ],
      sortOrder: [SortOrder.ascending],
    );
    if (!mounted || fetchId != _fetchId) return null;
    if (response.body == null) return null;
    newState = newState.copyWith(photos: response.body?.items.toList());
    state = newState;
    return response;
  }
}
