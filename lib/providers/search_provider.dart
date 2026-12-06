import 'package:chopper/chopper.dart';
import 'package:fladder/models/search_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

final searchProvider = StateNotifierProvider<SearchNotifier, SearchModel>((ref) {
  return SearchNotifier(ref);
});

class SearchNotifier extends StateNotifier<SearchModel> {
  SearchNotifier(this.ref) : super(SearchModel());

  final Ref ref;
  int _requestId = 0;

  late final JellyService api = ref.read(jellyApiProvider);

  Future<Response?> searchQuery() async {
    final query = state.searchQuery.trim();
    if (query.isEmpty) {
      _requestId++;
      state = state.copyWith(
        loading: false,
        resultCount: 0,
        results: const {},
      );
      return null;
    }

    final requestId = ++_requestId;
    state = state.copyWith(loading: true);
    try {
      final response = await api.itemsGet(
        recursive: true,
        searchTerm: query,
      );
      if (!mounted || _requestId != requestId) return null;

      state = state.copyWith(
        resultCount: response.body?.totalRecordCount ?? 0,
        results: response.body?.items.groupedItems ?? const {},
      );
      return response;
    } finally {
      if (mounted && _requestId == requestId) {
        state = state.copyWith(loading: false);
      }
    }
  }

  void setQuery(String searchQuery) {
    if (searchQuery.trim().isEmpty) {
      _requestId++;
      state = state.copyWith(
        searchQuery: searchQuery,
        loading: false,
        resultCount: 0,
        results: const {},
      );
      return;
    }
    state = state.copyWith(searchQuery: searchQuery);
  }

  void clear() {
    _requestId++;
    state = SearchModel();
  }
}
