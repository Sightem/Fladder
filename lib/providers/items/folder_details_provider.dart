import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/items/folder_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

final folderDetailsProvider =
    StateNotifierProvider.autoDispose.family<FolderDetailsNotifier, FolderModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return FolderDetailsNotifier(ref);
});

class FolderDetailsNotifier extends StateNotifier<FolderModel?> {
  FolderDetailsNotifier(this.ref) : super(null);

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(String id) async {
    final fetchId = ++_fetchId;
    final folderItem = await api.usersUserIdItemsItemIdGet(itemId: id);
    if (!mounted || fetchId != _fetchId) return null;

    final fetchedFolder = folderItem.body;
    if (fetchedFolder is FolderModel) {
      state = fetchedFolder.copyWith(items: state?.items ?? fetchedFolder.items);
    }

    final response = await api.itemsGet(
      parentId: id,
      sortBy: [ItemSortBy.sortname, ItemSortBy.name],
      sortOrder: [SortOrder.ascending],
      fields: [
        ItemFields.primaryimageaspectratio,
        ItemFields.childcount,
      ],
    );
    if (!mounted || fetchId != _fetchId) return response;

    state = state?.copyWith(items: response.body?.items.where((element) => element.childCount != 0).toList());
    return response;
  }
}
