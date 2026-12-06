import 'dart:async';
import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/favourites_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/jellyfin_websocket_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';

final favouritesProvider = StateNotifierProvider<FavouritesNotifier, FavouritesModel>((ref) {
  return FavouritesNotifier(ref);
});

class FavouritesNotifier extends StateNotifier<FavouritesModel> {
  FavouritesNotifier(this.ref) : super(FavouritesModel()) {
    ref.listen(jellyfinWebSocketProvider, (previous, next) {
      next.whenData(_handleWebSocketEvent);
    });
  }

  final Ref ref;

  late final api = ref.read(jellyApiProvider);

  bool _fetched = false;
  Timer? _refreshTimer;
  int _fetchGeneration = 0;

  static const _favouriteKinds = [
    BaseItemKind.movie,
    BaseItemKind.episode,
    BaseItemKind.series,
    BaseItemKind.video,
    BaseItemKind.photo,
    BaseItemKind.book,
    BaseItemKind.photoalbum,
    BaseItemKind.musicalbum,
    BaseItemKind.audio,
  ];
  static const _maxConcurrency = 4;

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _handleWebSocketEvent(JellyfinWebSocketEvent event) {
    if (!_fetched) return;
    final favouriteIds = [...state.favourites.values.expand((items) => items), ...state.people].map((item) => item.id);
    final affected = switch (event) {
      JellyfinUserDataChanged() => event.isForUser(ref.read(userProvider)?.id) &&
          event.userDataByItemId.entries.any((entry) => entry.value.isFavourite != favouriteIds.contains(entry.key)),
      JellyfinLibraryChanged() => favouriteIds.any({...event.updatedIds, ...event.removedIds}.contains),
      JellyfinWebSocketReconnected() => true,
    };
    if (!affected) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 750), () {
      if (!mounted) return;
      unawaited(fetchFavourites());
    });
  }

  Future<void> fetchFavourites() async {
    if (state.loading) return;

    final generation = ++_fetchGeneration;
    state = state.copyWith(loading: true);
    try {
      await _fetchMoviesAndSeries(generation);
      if (!mounted || _fetchGeneration != generation) return;
      await _fetchPeople(generation);
      if (!mounted || _fetchGeneration != generation) return;
      _fetched = true;
    } finally {
      if (mounted && _fetchGeneration == generation) {
        state = state.copyWith(loading: false);
      }
    }
  }

  Future<void> _fetchMoviesAndSeries(int generation) async {
    final results = List<List<ItemBaseModel>>.filled(_favouriteKinds.length, const []);
    var nextIndex = 0;

    Future<void> worker() async {
      while (mounted && _fetchGeneration == generation) {
        final index = nextIndex++;
        if (index >= _favouriteKinds.length) return;
        final kind = _favouriteKinds[index];
        try {
          final items = await fetchTypes(null, [kind]);
          if (!mounted || _fetchGeneration != generation) return;
          results[index] = items;
        } catch (e) {
          log('Failed to fetch favourites for $kind: $e');
        }
      }
    }

    await Future.wait(List.generate(_maxConcurrency, (_) => worker()));
    if (!mounted || _fetchGeneration != generation) return;

    final combined = results.expand((list) => list).toList();
    state = state.copyWith(favourites: combined.groupedItems);
  }

  Future<List<ItemBaseModel>> fetchTypes(String? id, List<BaseItemKind>? includeItemTypes) async {
    return (await api.itemsGet(
          parentId: id,
          isFavorite: true,
          recursive: true,
          limit: 15,
          fields: [
            ItemFields.overview,
            ItemFields.genres,
            ItemFields.parentid,
          ],
          includeItemTypes: includeItemTypes,
          sortOrder: [SortOrder.ascending],
          sortBy: [ItemSortBy.seriessortname, ItemSortBy.sortname, ItemSortBy.datelastcontentadded],
        ))
            .body
            ?.items ??
        [];
  }

  Future<Response<List<ItemBaseModel>>?> _fetchPeople(int generation) async {
    try {
      final response = await api.personsGet(
        limit: 20,
        isFavorite: true,
      );
      if (!mounted || _fetchGeneration != generation) return null;
      state = state.copyWith(people: response.body ?? []);
      return response;
    } catch (e) {
      log('Failed to fetch favourite people: $e');
      return null;
    }
  }

  void setSearch(String value) {
    state = state.copyWith(searchQuery: value);
  }

  void clear() {
    _fetchGeneration++;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _fetched = false;
    state = FavouritesModel();
  }
}
