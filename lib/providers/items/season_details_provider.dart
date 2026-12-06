import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:logging/logging.dart' as logging;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/season_model.dart';
import 'package:fladder/models/items/special_feature_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

final seasonDetailsProvider =
    StateNotifierProvider.autoDispose.family<SeasonDetailsNotifier, SeasonModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return SeasonDetailsNotifier(ref);
});

class SeasonDetailsNotifier extends StateNotifier<SeasonModel?> {
  SeasonDetailsNotifier(this.ref) : super(null);

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(String seasonId) async {
    final fetchId = ++_fetchId;
    final season = await api.usersUserIdItemsItemIdGet(itemId: seasonId);
    if (!mounted || fetchId != _fetchId) return null;

    final fetched = season.body;
    if (fetched is! SeasonModel) return season;

    final episodes = await api.showsSeriesIdEpisodesGet(
      seriesId: fetched.seriesId,
      seasonId: fetched.id,
      season: fetched.season,
      fields: [
        ItemFields.overview,
        ItemFields.candelete,
        ItemFields.candownload,
        ItemFields.parentid,
      ],
    );
    if (!mounted || fetchId != _fetchId) return season;

    List<BaseItemDto> specialFeatures;
    try {
      specialFeatures = (await api.itemsItemIdSpecialFeaturesGet(itemId: seasonId)).body ?? [];
    } on Exception catch (e, s) {
      specialFeatures = [];
      log("Failed to get special features for season id $seasonId due to $e",
          level: logging.Level.WARNING.value, error: e, stackTrace: s);
    }
    if (!mounted || fetchId != _fetchId) return season;

    state = fetched.copyWith(
      episodes: EpisodeModel.episodesFromDto(episodes.body?.items, ref).toList(),
      specialFeatures: SpecialFeatureModel.specialFeaturesFromDto(specialFeatures, ref).toList(),
    );
    return season;
  }
}
