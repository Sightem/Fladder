import 'dart:io';

import 'package:chopper/chopper.dart';
import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/library_search/library_search_options.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

class BookProviderModel {
  final List<BookModel> chapters;
  final ItemBaseModel? parentModel;
  BookProviderModel({
    this.chapters = const [],
    this.parentModel,
  });

  BookModel? get book => chapters.firstOrNull;

  ImagesData? get cover => parentModel?.getPosters ?? book?.getPosters;

  List<BookModel> get allBooks {
    if (chapters.isEmpty) return [book].nonNulls.toList();
    return chapters;
  }

  bool get collectionPlayed {
    if (chapters.isEmpty) return book?.userData.played ?? false;
    for (var i = 0; i < chapters.length; i++) {
      if (!chapters[i].userData.played) {
        return false;
      }
    }
    return true;
  }

  BookModel? get nextUp {
    if (chapters.isEmpty) return book;
    return chapters.lastWhereOrNull((element) => element.currentPage != 0) ??
        chapters.firstWhereOrNull((element) => !element.userData.played) ??
        chapters.first;
  }

  BookModel? nextChapter(BookModel? currentBook) {
    if (currentBook == null || chapters.isEmpty) return null;

    final currentChapter = chapters.indexOf(currentBook);
    if (currentChapter < 0 || currentChapter >= chapters.length - 1) return null;

    return chapters[currentChapter + 1];
  }

  BookModel? previousChapter(BookModel? currentBook) {
    if (currentBook == null || chapters.isEmpty) return null;

    final currentChapter = chapters.indexOf(currentBook);
    if (currentChapter <= 0) return null;

    return chapters[currentChapter - 1];
  }

  BookProviderModel copyWith({
    List<BookModel>? chapters,
    ValueGetter<ItemBaseModel?>? parentModel,
  }) {
    return BookProviderModel(
      chapters: chapters ?? this.chapters,
      parentModel: parentModel != null ? parentModel.call() : this.parentModel,
    );
  }
}

final bookDetailsProvider =
    StateNotifierProvider.autoDispose.family<BookDetailsProviderNotifier, BookProviderModel, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return BookDetailsProviderNotifier(ref);
});

class BookDetailsProviderNotifier extends StateNotifier<BookProviderModel> {
  BookDetailsProviderNotifier(this.ref) : super(BookProviderModel());

  final Ref ref;

  late Directory savedDirectory;

  JellyService get api => ref.read(jellyApiProvider);

  int _fetchId = 0;

  Future<Response?> fetchDetails(BookModel book) async {
    final fetchId = ++_fetchId;
    state = state.copyWith(
      parentModel: () => state.book ?? book,
    );
    final String bookId = state.book?.id ?? book.id;

    final response = await api.usersUserIdItemsItemIdGet(itemId: bookId);
    if (!mounted || fetchId != _fetchId) return null;
    final openedBook = response.body;
    if (openedBook == null) return response;

    final parentId = openedBook.parentId;
    ItemBaseModel? parentModel;
    var parentIsView = true;

    if (parentId != null && parentId.isNotEmpty) {
      final parentResponse = await api.usersUserIdItemsItemIdGet(itemId: parentId);
      if (!mounted || fetchId != _fetchId) return null;
      parentModel = parentResponse.body;

      if (parentModel != null) {
        final getViews = await api.usersUserIdViewsGet();
        if (!mounted || fetchId != _fetchId) return null;
        // Hacky solution for determining parent views
        parentIsView =
            getViews.body?.items?.firstWhereOrNull((element) => element.name == parentModel?.name) != null;
      }
    }

    Response<ServerQueryResult>? siblingsResponse;
    if (!parentIsView && parentModel != null) {
      siblingsResponse = await api.itemsGet(
        parentId: parentModel.id,
        recursive: true,
        sortBy: SortingOptions.sortName.toSortBy,
        fields: [
          ItemFields.genres,
          ItemFields.parentid,
          ItemFields.tags,
          ItemFields.datecreated,
          ItemFields.datelastmediaadded,
          ItemFields.parentid,
          ItemFields.overview,
          ItemFields.originaltitle,
          ItemFields.primaryimageaspectratio,
        ],
        includeItemTypes: [
          BaseItemKind.book,
        ],
      );
      if (!mounted || fetchId != _fetchId) return null;
    }

    state = state.copyWith(
      parentModel: !parentIsView && parentModel != null ? () => parentModel : null,
      chapters: (siblingsResponse?.body?.items ?? [openedBook]).whereType<BookModel>().toList(),
    );

    return response;
  }
}
