import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:chopper/chopper.dart';
import 'package:collection/collection.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.enums.swagger.dart';
import 'package:fladder/models/collection_types.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/recommended_model.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/jellyfin_websocket_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/util/localization_helper.dart';

part 'library_screen_provider.freezed.dart';
part 'library_screen_provider.g.dart';

enum LibraryViewType {
  recommended,
  favourites,
  genres;

  const LibraryViewType();

  String label(BuildContext context) => switch (this) {
        LibraryViewType.recommended => context.localized.recommended,
        LibraryViewType.favourites => context.localized.favorites,
        LibraryViewType.genres => context.localized.genre(2),
      };

  IconData get icon => switch (this) {
        LibraryViewType.recommended => IconsaxPlusLinear.star,
        LibraryViewType.favourites => IconsaxPlusLinear.heart,
        LibraryViewType.genres => IconsaxPlusLinear.hierarchy_3,
      };

  IconData get iconSelected => switch (this) {
        LibraryViewType.recommended => IconsaxPlusBold.star,
        LibraryViewType.favourites => IconsaxPlusBold.heart,
        LibraryViewType.genres => IconsaxPlusBold.hierarchy_3,
      };
}

@Freezed(fromJson: false, toJson: false, copyWith: true)
abstract class LibraryScreenModel with _$LibraryScreenModel {
  factory LibraryScreenModel({
    @Default([]) List<ViewModel> views,
    ViewModel? selectedViewModel,
    @Default({LibraryViewType.recommended, LibraryViewType.favourites}) Set<LibraryViewType> viewType,
    @Default([]) List<RecommendedModel> recommendations,
    @Default([]) List<RecommendedModel> genres,
    @Default([]) List<ItemBaseModel> favourites,
  }) = _LibraryScreenModel;
}

@Riverpod(keepAlive: true)
class LibraryScreen extends _$LibraryScreen {
  late final JellyService api = ref.read(jellyApiProvider);

  Timer? _refreshTimer;
  int _fetchGeneration = 0;

  static const _maxGenreConcurrency = 4;

  @override
  LibraryScreenModel build() {
    ref.onDispose(() => _refreshTimer?.cancel());
    ref.listen(jellyfinWebSocketProvider, (previous, next) {
      next.whenData(_handleWebSocketEvent);
    });
    return LibraryScreenModel();
  }

  void _handleWebSocketEvent(JellyfinWebSocketEvent event) {
    final selectedView = state.selectedViewModel;
    if (selectedView == null) return;
    final affected = switch (event) {
      JellyfinUserDataChanged() => event.isForUser(ref.read(userProvider)?.id),
      JellyfinLibraryChanged() => event.libraryIds.isEmpty || event.libraryIds.contains(selectedView.id),
      JellyfinWebSocketReconnected() => true,
    };
    if (!affected) return;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 750), () {
      if (!ref.mounted) return;
      final currentView = state.selectedViewModel;
      if (currentView == null) return;
      unawaited(loadLibrary(currentView).catchError((_) => null));
    });
  }

  Future<void> fetchAllLibraries() async {
    final generation = ++_fetchGeneration;
    final views = await ref.read(viewsProvider.notifier).fetchViews();
    if (!ref.mounted || _fetchGeneration != generation) return;

    final fetchedViews = views?.views.toList() ?? ref.read(viewsProvider).views.toList();
    final currentSelectedId = state.selectedViewModel?.id;
    final validatedSelected =
        fetchedViews.firstWhereOrNull((v) => v.id == currentSelectedId) ?? fetchedViews.firstOrNull;

    state = state.copyWith(
      views: fetchedViews,
      selectedViewModel: validatedSelected,
      recommendations: validatedSelected == null ? const [] : state.recommendations,
      genres: validatedSelected == null ? const [] : state.genres,
      favourites: validatedSelected == null ? const [] : state.favourites,
    );
    if (validatedSelected == null) return;
    await _loadLibraryForGeneration(validatedSelected, generation);
  }

  Future<void> selectLibrary(ViewModel viewModel) async {
    state = state.copyWith(selectedViewModel: viewModel);
  }

  Future<void> setViewType(Set<LibraryViewType> type) async {
    state = state.copyWith(viewType: type);
  }

  Future<Response?> loadLibrary(ViewModel viewModel) async {
    final generation = ++_fetchGeneration;
    return _loadLibraryForGeneration(viewModel, generation);
  }

  Future<Response?> _loadLibraryForGeneration(ViewModel viewModel, int generation) async {
    if (state.viewType.contains(LibraryViewType.recommended)) {
      await loadRecommendations(viewModel, generation: generation);
      if (!ref.mounted || _fetchGeneration != generation) return null;
    }
    if (state.viewType.contains(LibraryViewType.favourites)) {
      await loadFavourites(viewModel, generation: generation);
      if (!ref.mounted || _fetchGeneration != generation) return null;
    }
    if (state.viewType.contains(LibraryViewType.genres)) {
      await loadGenres(viewModel, generation: generation);
    }
    return null;
  }

  Future<void> loadResume(ViewModel viewModel) async {}

  Future<void> loadRecommendations(ViewModel viewModel, {int? generation}) async {
    RecommendedModel continueRecommendations = RecommendedModel(name: const Continue(), posters: []);
    RecommendedModel nextUpRecommendations = RecommendedModel(name: const NextUp(), posters: []);
    RecommendedModel latestRecommendations = RecommendedModel(name: const Latest(), posters: []);
    List<RecommendedModel> otherRecommendations = [];

    final resume = await api.usersUserIdItemsResumeGet(
      parentId: viewModel.id,
      limit: 9,
      enableUserData: true,
      fields: [
        ItemFields.overview,
        ItemFields.primaryimageaspectratio,
      ],
      enableImageTypes: [
        ImageType.primary,
        ImageType.banner,
        ImageType.screenshot,
      ],
      mediaTypes: [MediaType.video],
      enableTotalRecordCount: false,
    );
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return;
    continueRecommendations = RecommendedModel(
      name: const Continue(),
      posters: resume.body?.items?.map((e) => ItemBaseModel.fromBaseDto(e, ref)).toList() ?? [],
      type: null,
    );

    if (viewModel.collectionType == CollectionType.movies) {
      final response = await api.moviesRecommendationsGet(
        parentId: viewModel.id,
        categoryLimit: 6,
        fields: [
          ItemFields.overview,
          ItemFields.primaryimageaspectratio,
        ],
        itemLimit: 9,
      );
      if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return;
      otherRecommendations = (response.body?.map(
                (e) => RecommendedModel.fromBaseDto(e, ref),
              ) ??
              [])
          .toList();
    }

    final nextUp = await api.showsNextUpGet(
      parentId: viewModel.id,
      limit: 9,
      imageTypeLimit: 1,
      fields: [
        ItemFields.mediasourcecount,
        ItemFields.primaryimageaspectratio,
        ItemFields.overview,
      ],
    );
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return;
    final latest = await api.usersUserIdItemsGet(
      parentId: viewModel.id,
      sortBy: [ItemSortBy.datelastcontentadded, ItemSortBy.datecreated, ItemSortBy.sortname],
      sortOrder: [SortOrder.descending],
      limit: 9,
      includeItemTypes: viewModel.collectionType.itemKinds.expand((e) => e.dtoKind).toList(),
    );
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return;
    latestRecommendations = RecommendedModel(
      name: const Latest(),
      posters: latest.body?.items?.map((e) => ItemBaseModel.fromBaseDto(e, ref)).toList() ?? [],
      type: null,
    );

    nextUpRecommendations = RecommendedModel(
      name: const NextUp(),
      posters: nextUp.body?.items?.map((e) => ItemBaseModel.fromBaseDto(e, ref)).toList() ?? [],
      type: null,
    );

    state = state.copyWith(
      recommendations: [
        continueRecommendations,
        nextUpRecommendations,
        latestRecommendations,
        ...otherRecommendations,
      ]..removeWhere((element) => element.posters.isEmpty),
    );
  }

  Future<Response?> loadFavourites(ViewModel viewModel, {int? generation}) async {
    final response = await api.itemsGet(
      parentId: viewModel.id,
      isFavorite: true,
      recursive: true,
      limit: 9,
      includeItemTypes: viewModel.collectionType.itemKinds.expand((e) => e.dtoKind).toList(),
      enableImageTypes: [ImageType.primary],
      fields: [
        ItemFields.mediasourcecount,
        ItemFields.primaryimageaspectratio,
        ItemFields.overview,
      ],
      enableTotalRecordCount: false,
    );
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return null;

    state = state.copyWith(favourites: response.body?.items ?? []);
    return response;
  }

  Future<Response?> loadGenres(ViewModel viewModel, {int? generation}) async {
    final itemKinds = viewModel.collectionType.itemKinds.expand((e) => e.dtoKind).toList();
    final genres = await api.genresGet(
      sortBy: [ItemSortBy.sortname],
      sortOrder: [SortOrder.ascending],
      includeItemTypes: itemKinds.isEmpty ? null : itemKinds,
      parentId: viewModel.id,
    );
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return null;

    final filteredGenres = (genres.body?.items?.map(
              (item) => GenreItems(id: item.id ?? "", name: item.name ?? ""),
            ) ??
            [])
        .toList();

    if (filteredGenres.isEmpty) {
      state = state.copyWith(genres: const []);
      return null;
    }

    final results = List<RecommendedModel?>.filled(filteredGenres.length, null);
    var nextIndex = 0;

    Future<void> worker() async {
      while (ref.mounted && (generation == null || _fetchGeneration == generation)) {
        final index = nextIndex++;
        if (index >= filteredGenres.length) return;
        final genre = filteredGenres[index];
        try {
          final response = await api.itemsGet(
            parentId: viewModel.id,
            genreIds: [genre.id],
            limit: 9,
            recursive: true,
            includeItemTypes: itemKinds,
            enableImageTypes: [ImageType.primary],
            fields: [
              ItemFields.mediasourcecount,
              ItemFields.primaryimageaspectratio,
              ItemFields.overview,
            ],
            sortBy: [ItemSortBy.random],
            enableTotalRecordCount: false,
            imageTypeLimit: 1,
            sortOrder: [SortOrder.ascending],
          );
          if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return;
          final items = response.body?.items;
          if (items != null && items.isNotEmpty) {
            results[index] = RecommendedModel(name: Other(genre.name), posters: items);
          }
        } catch (_) {}
      }
    }

    await Future.wait(List.generate(_maxGenreConcurrency, (_) => worker()));
    if (!ref.mounted || (generation != null && _fetchGeneration != generation)) return null;

    state = state.copyWith(
      genres: results.whereType<RecommendedModel>().toList(),
    );

    return null;
  }

  void clear() {
    _fetchGeneration++;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    state = LibraryScreenModel();
  }
}
