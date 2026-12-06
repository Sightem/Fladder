import 'package:chopper/chopper.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';

class EpisodeDetailModel {
  final SeriesModel? series;
  final List<EpisodeModel> episodes;
  final EpisodeModel? episode;
  final List<Person> guestActors;
  EpisodeDetailModel({
    this.series,
    this.episodes = const [],
    this.episode,
    this.guestActors = const [],
  });

  EpisodeDetailModel copyWith({
    SeriesModel? series,
    List<EpisodeModel>? episodes,
    EpisodeModel? episode,
    List<Person>? guestActors,
  }) {
    return EpisodeDetailModel(
      series: series ?? this.series,
      episodes: episodes ?? this.episodes,
      episode: episode ?? this.episode,
      guestActors: guestActors ?? this.guestActors,
    );
  }
}

final episodeDetailsProvider =
    StateNotifierProvider.autoDispose.family<EpisodeDetailsProvider, EpisodeDetailModel, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return EpisodeDetailsProvider(ref);
});

class EpisodeDetailsProvider extends StateNotifier<EpisodeDetailModel> {
  EpisodeDetailsProvider(this.ref) : super(EpisodeDetailModel());

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(ItemBaseModel item) async {
    final fetchId = ++_fetchId;
    try {
      final seriesResponse = await api.usersUserIdItemsItemIdGet(itemId: item.parentBaseModel.id);
      if (!mounted || fetchId != _fetchId) return null;
      final fetchedSeries = seriesResponse.body;
      if (fetchedSeries is! SeriesModel) {
        await _tryToCreateOfflineState(item, fetchId);
        return null;
      }

      final episodes = await api.showsSeriesIdEpisodesGet(seriesId: item.parentBaseModel.id);
      if (!mounted || fetchId != _fetchId) return null;
      final fetchedEpisodes = episodes.body;
      if (fetchedEpisodes == null) return null;

      final episodeResponse = await api.usersUserIdItemsItemIdGet(itemId: item.id);
      if (!mounted || fetchId != _fetchId) return null;
      final fetchedEpisode = episodeResponse.body;
      if (fetchedEpisode is! EpisodeModel) return null;

      state = state.copyWith(
        series: fetchedSeries,
        episodes: EpisodeModel.episodesFromDto(fetchedEpisodes.items, ref),
        episode: fetchedEpisode,
      );

      return seriesResponse;
    } catch (e) {
      await _tryToCreateOfflineState(item, fetchId);
      return null;
    }
  }

  Future<void> _tryToCreateOfflineState(ItemBaseModel item, int fetchId) async {
    final syncNotifier = ref.read(syncProvider.notifier);
    final rawEpisode = (await syncNotifier.getSyncedItem(item.id))?.itemModel;
    if (!mounted || fetchId != _fetchId) return;
    if (rawEpisode is! EpisodeModel) return;

    final seriesSyncedItem = await syncNotifier.getSyncedItem(rawEpisode.parentBaseModel.id);
    if (!mounted || fetchId != _fetchId || seriesSyncedItem == null) return;

    final rawSeries = seriesSyncedItem.itemModel;
    if (rawSeries is! SeriesModel) return;

    final episodes = (await syncNotifier.getNestedChildren(seriesSyncedItem))
        .map((e) => e.itemModel)
        .whereType<EpisodeModel>()
        .toList();
    if (!mounted || fetchId != _fetchId) return;

    state = state.copyWith(
      series: rawSeries,
      episode: episodes.firstWhereOrNull((element) => element.id == item.id) ?? rawEpisode,
      episodes: episodes,
    );
  }

  void updateEpisode(EpisodeModel episode) {
    state = state.copyWith(episode: episode);
  }
}
