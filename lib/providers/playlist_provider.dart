import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/playlist_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/util/map_bool_helper.dart';

/// Playlist membership lookups kept in flight at once. Sending them all at
/// once floods the connection on libraries holding hundreds of playlists, and
/// every other request queues up behind them.
const _membershipLookupConcurrency = 5;

final playlistStateProvider = StateProvider<List<PlaylistModel>>((ref) => []);

class _PlaylistProviderModel {
  final bool isLoading;
  final List<ItemBaseModel> items;
  final Map<PlaylistModel, bool?> collections;
  _PlaylistProviderModel({
    this.isLoading = false,
    required this.items,
    required this.collections,
  });

  _PlaylistProviderModel copyWith({
    bool? isLoading,
    List<ItemBaseModel>? items,
    Map<PlaylistModel, bool?>? collections,
  }) {
    return _PlaylistProviderModel(
      isLoading: isLoading ?? this.isLoading,
      items: items ?? this.items,
      collections: collections ?? this.collections,
    );
  }
}

final playlistProvider = StateNotifierProvider.autoDispose<PlaylistNotifier, _PlaylistProviderModel>((ref) {
  return PlaylistNotifier(ref);
});

class PlaylistNotifier extends StateNotifier<_PlaylistProviderModel> {
  PlaylistNotifier(this.ref) : super(_PlaylistProviderModel(items: [], collections: {}));
  final Ref ref;
  int _generation = 0;

  /// Maps `playlistId -> { mediaItemId -> [playlistItemId, ...] }` so removals
  /// send Jellyfin's required `PlaylistItemId` values as `entryIds`.
  final Map<String, Map<String, List<String>>> _playlistEntryIds = {};

  late final JellyService api = ref.read(jellyApiProvider);

  Future<void> setItems(List<ItemBaseModel> items) async {
    final generation = ++_generation;
    _playlistEntryIds.clear();
    final playlists = ref.read(playlistStateProvider);
    state = state.copyWith(
      collections: Map.fromIterables(playlists, List.generate(playlists.length, (index) => null)),
      items: items,
      isLoading: true,
    );
    return _init(generation);
  }

  Future<void> _init(int generation) async {
    try {
      final serverPlaylists = await api.usersUserIdItemsGet(
        recursive: true,
        includeItemTypes: [
          BaseItemKind.playlist,
        ],
      );
      if (!mounted || _generation != generation) return;

      final playlists = serverPlaylists.body?.items?.map((e) => PlaylistModel.fromBaseDto(e, ref)).toList() ?? [];

      ref.read(playlistStateProvider.notifier).state = playlists;

      state = state.copyWith(
        collections: Map.fromIterables(playlists, List.generate(playlists.length, (index) => null)),
      );

      await _markPlaylistsHoldingItem(playlists, generation);
    } finally {
      if (mounted && _generation == generation) {
        state = state.copyWith(isLoading: false);
      }
    }
  }

  /// Marks the playlists that already hold the item being added.
  ///
  /// Jellyfin has no bulk endpoint for this, so it costs one request per
  /// playlist and they are spread over [_membershipLookupConcurrency] workers.
  Future<void> _markPlaylistsHoldingItem(List<PlaylistModel> playlists, int generation) async {
    final targetIds = state.items.map((e) => e.id).toSet();

    if (targetIds.isEmpty || playlists.isEmpty) {
      if (!mounted || _generation != generation) return;
      state = state.copyWith(collections: {for (final playlist in playlists) playlist: false});
      return;
    }

    var next = 0;

    Future<void> resolveNext() async {
      while (mounted && _generation == generation) {
        final index = next++;
        if (index >= playlists.length) return;

        final playlist = playlists[index];
        final holdsItem = await _playlistHoldsItems(playlist, targetIds, generation);
        if (!mounted || _generation != generation) return;

        state = state.copyWith(collections: state.collections.setKey(playlist, holdsItem));
      }
    }

    await Future.wait(List.generate(_membershipLookupConcurrency, (_) => resolveNext()));
  }

  /// Whether [playlist] contains [targetIds], or null when it could not be read
  /// or only partially matches. Also records `mediaId -> [playlistItemId]` for
  /// accurate `DELETE /Playlists/{id}/Items`.
  Future<bool?> _playlistHoldsItems(PlaylistModel playlist, Set<String> targetIds, int generation) async {
    try {
      final itemList = await api.playlistsPlaylistIdItemsGet(
        playlistId: playlist.id,
        enableImages: false,
        enableUserData: false,
        fields: [],
      );
      if (!mounted || _generation != generation) return null;

      final entryMap = <String, List<String>>{};
      final containedIds = <String>{};
      for (final item in itemList.body?.items ?? const <ItemBaseModel>[]) {
        containedIds.add(item.id);
        final entryId = item.playlistId;
        if (entryId != null && entryId.isNotEmpty) {
          entryMap.putIfAbsent(item.id, () => []).add(entryId);
        }
      }
      _playlistEntryIds[playlist.id] = entryMap;

      final matchedCount = targetIds.where(containedIds.contains).length;
      if (matchedCount == 0) return false;
      if (matchedCount == targetIds.length) return true;
      return null;
    } catch (e) {
      // One unreadable playlist should not take the whole sheet down with it.
      log('Could not read the items of playlist ${playlist.id}: $e');
      return null;
    }
  }

  Future<List<String>> _resolveEntryIds(PlaylistModel playlist) async {
    final targetIds = state.items.map((e) => e.id).toSet();
    final cached = _playlistEntryIds[playlist.id];
    final entryIds = <String>{};

    if (cached != null) {
      for (final id in targetIds) {
        final mapped = cached[id];
        if (mapped != null) {
          entryIds.addAll(mapped);
        }
      }
    }

    if (entryIds.isEmpty) {
      for (final item in state.items) {
        final pid = item.playlistId;
        if (pid != null && pid.isNotEmpty) {
          entryIds.add(pid);
        }
      }
    }

    if (entryIds.isEmpty) {
      try {
        final itemList = await api.playlistsPlaylistIdItemsGet(
          playlistId: playlist.id,
          enableImages: false,
          enableUserData: false,
          fields: [],
        );
        for (final item in itemList.body?.items ?? const <ItemBaseModel>[]) {
          if (targetIds.contains(item.id)) {
            final pid = item.playlistId;
            if (pid != null && pid.isNotEmpty) {
              entryIds.add(pid);
            }
          }
        }
      } catch (e) {
        log('Could not resolve playlist entryIds for ${playlist.id}: $e');
      }
    }

    return entryIds.toList();
  }

  Future<Response> addToPlaylist({required PlaylistModel playlist}) async {
    final response =
        await api.playlistsPlaylistIdItemsPost(playlistId: playlist.id, ids: state.items.map((e) => e.id).toList());
    if (!mounted) return response;
    if (response.isSuccessful) {
      final generation = ++_generation;
      state = state.copyWith(isLoading: true);
      await _init(generation);
    }
    return response;
  }

  Future<Response> removeFromPlaylist({required PlaylistModel playlist}) async {
    final entryIds = await _resolveEntryIds(playlist);
    if (!mounted) {
      return Response(http.Response('', 499), null);
    }
    final response = await api.playlistsPlaylistIdItemsDelete(
      playlistId: playlist.id,
      entryIds: entryIds,
    );
    if (!mounted) return response;
    if (response.isSuccessful) {
      final generation = ++_generation;
      state = state.copyWith(isLoading: true);
      await _init(generation);
    }
    return response;
  }

  Future<Response> addToNewPlaylist({required String name}) async {
    final result = await api.playlistsPost(name: name, ids: state.items.map((e) => e.id).toList(), body: null);
    if (!mounted) return result;
    if (result.isSuccessful) {
      final generation = ++_generation;
      state = state.copyWith(isLoading: true);
      await _init(generation);
    }
    return result;
  }
}
