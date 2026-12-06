import 'package:flutter/widgets.dart';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/api_result.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/models/boxset_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/album_model.dart';
import 'package:fladder/models/items/artist_model.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/person_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

class IdentifyModel {
  final ItemBaseModel? item;
  final String searchString;
  final List<ExternalIdInfo> externalIds;
  final Map<String, String> keys;
  final List<RemoteSearchResult> results;
  final int? year;
  final bool replaceAllImages;
  final bool processing;
  IdentifyModel({
    this.item,
    this.searchString = "",
    this.externalIds = const [],
    this.keys = const {},
    this.results = const [],
    this.year,
    this.replaceAllImages = true,
    this.processing = false,
  });

  Map<String, dynamic> get body => {
        "SearchInfo": {
          "ProviderIds": keys,
          "Name": searchString,
          "Year": year,
        },
        "ItemId": item?.id,
      }..removeWhere((key, value) => value == null);

  IdentifyModel copyWith({
    ValueGetter<ItemBaseModel?>? item,
    String? searchString,
    List<ExternalIdInfo>? externalIds,
    Map<String, String>? keys,
    List<RemoteSearchResult>? results,
    ValueGetter<int?>? year,
    bool? replaceAllImages,
    bool? processing,
  }) {
    return IdentifyModel(
      item: item != null ? item() : this.item,
      searchString: searchString ?? this.searchString,
      externalIds: externalIds ?? this.externalIds,
      keys: keys ?? this.keys,
      results: results ?? this.results,
      year: year != null ? year() : this.year,
      replaceAllImages: replaceAllImages ?? this.replaceAllImages,
      processing: processing ?? this.processing,
    );
  }
}

final identifyProvider = StateNotifierProvider.autoDispose.family<IdentifyNotifier, IdentifyModel, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return IdentifyNotifier(ref, id);
});

class IdentifyNotifier extends StateNotifier<IdentifyModel> {
  IdentifyNotifier(this.ref, this.id) : super(IdentifyModel());

  final String id;
  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);

  Future<void> fetchInformation() async {
    state = state.copyWith(processing: true);
    try {
      final item = await api.usersUserIdItemsItemIdGet(itemId: id);
      if (!mounted) return;
      final itemModel = item.body;
      if (itemModel == null) return;
      final response = await api.itemsItemIdExternalIdInfosGet(itemId: id);
      if (!mounted) return;
      final externalIds = response.body ?? const <ExternalIdInfo>[];
      state = state.copyWith(
        item: () => itemModel,
        externalIds: externalIds,
        searchString: itemModel.name,
        year: () => itemModel.overview.yearAired,
        keys: {
          for (final element in externalIds)
            if (element.key != null && element.key!.isNotEmpty) element.key!: "",
        },
      );
    } finally {
      if (mounted) {
        state = state.copyWith(processing: false);
      }
    }
  }

  IdentifyModel update(IdentifyModel Function(IdentifyModel state) cb) => state = cb(state);

  void clearFields() {
    final clearedKeys = Map<String, String>.of(state.keys)..updateAll((key, value) => "");
    state = state.copyWith(
      searchString: "",
      year: () => null,
      keys: clearedKeys,
    );
  }

  void updateKey(MapEntry<String, String> map) {
    final updatedKeys = Map<String, String>.of(state.keys);
    updatedKeys[map.key] = map.value;
    state = state.copyWith(keys: updatedKeys);
  }

  Future<Response<List<RemoteSearchResult>>?> remoteSearch() async {
    final currentItem = state.item;
    if (currentItem == null) return null;
    state = state.copyWith(processing: true);
    try {
      final Response<List<RemoteSearchResult>> response = switch (currentItem) {
        SeriesModel _ => await api.itemsRemoteSearchSeriesPost(
            body: SeriesInfoRemoteSearchQuery.fromJson(state.body),
          ),
        BookModel _ => await api.api.itemsRemoteSearchBookPost(
            body: BookInfoRemoteSearchQuery.fromJson(state.body),
          ),
        BoxSetModel _ => await api.api.itemsRemoteSearchBoxSetPost(
            body: BoxSetInfoRemoteSearchQuery.fromJson(state.body),
          ),
        AlbumModel _ => await api.api.itemsRemoteSearchMusicAlbumPost(
            body: AlbumInfoRemoteSearchQuery.fromJson(state.body),
          ),
        ArtistModel _ => await api.api.itemsRemoteSearchMusicArtistPost(
            body: ArtistInfoRemoteSearchQuery.fromJson(state.body),
          ),
        PersonModel _ => await api.api.itemsRemoteSearchPersonPost(
            body: PersonLookupInfoRemoteSearchQuery.fromJson(state.body),
          ),
        ItemBaseModel item when item.type == FladderItemType.musicVideo =>
          await api.api.itemsRemoteSearchMusicVideoPost(
            body: MusicVideoInfoRemoteSearchQuery.fromJson(state.body),
          ),
        MovieModel _ || _ => await api.itemsRemoteSearchMoviePost(
            body: MovieInfoRemoteSearchQuery.fromJson(state.body),
          ),
      };
      if (!mounted) return response;
      state = state.copyWith(results: response.body ?? const []);
      return response;
    } finally {
      if (mounted) {
        state = state.copyWith(processing: false);
      }
    }
  }

  Future<ApiResult<dynamic>?> setIdentity(RemoteSearchResult result) async {
    final currentItem = state.item;
    if (currentItem == null) return null;
    state = state.copyWith(processing: true);
    try {
      final response = await api.itemsRemoteSearchApplyItemIdPost(
        itemId: currentItem.id,
        replaceAllImages: state.replaceAllImages,
        body: RemoteSearchResult.fromJson(result.toJson()),
      );
      return response.apiResult;
    } finally {
      if (mounted) {
        state = state.copyWith(processing: false);
      }
    }
  }
}
