import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:logging/logging.dart' as logging;

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/season_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/items/special_feature_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/connectivity_provider.dart';
import 'package:fladder/providers/related_provider.dart';
import 'package:fladder/providers/seerr_api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/util/item_base_model/item_base_model_extensions.dart';
import 'package:fladder/util/seerr_helpers.dart';

final seriesDetailsProvider =
    StateNotifierProvider.autoDispose.family<SeriesDetailViewNotifier, SeriesModel?, String>((ref, id) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return SeriesDetailViewNotifier(ref);
});

class SeriesDetailViewNotifier extends StateNotifier<SeriesModel?> {
  SeriesDetailViewNotifier(this.ref) : super(null);

  final Ref ref;

  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  Future<Response?> fetchDetails(ItemBaseModel seriesModel) async {
    final fetchId = ++_fetchId;
    try {
      if (seriesModel is SeriesModel) {
        state = state ?? seriesModel;
      }
      final response = await api.usersUserIdItemsItemIdGet(itemId: seriesModel.id);
      if (!mounted || fetchId != _fetchId) return null;
      final fetched = response.body;
      if (fetched is! SeriesModel) return null;

      final previousState = state;
      final baseState = fetched.copyWith(
        related: previousState?.related ?? const [],
        seerrRelated: previousState?.seerrRelated ?? const [],
        seerrRecommended: previousState?.seerrRecommended ?? const [],
        availableEpisodes: previousState?.availableEpisodes ?? const [],
        seasons: previousState?.seasons ?? const [],
        canDownload: previousState?.canDownload ?? false,
        selectedEpisode: previousState?.selectedEpisode,
      );

      state = baseState;

      final seasons = await api.showsSeriesIdSeasonsGet(
        seriesId: seriesModel.id,
        enableUserData: false,
      );
      if (!mounted || fetchId != _fetchId) return response;

      final episodes = await api.showsSeriesIdEpisodesGet(
        seriesId: seriesModel.id,
        enableUserData: true,
        fields: [
          ItemFields.mediastreams,
          ItemFields.mediasources,
          ItemFields.overview,
          ItemFields.candownload,
        ],
      );
      if (!mounted || fetchId != _fetchId) return response;

      final newEpisodes = EpisodeModel.episodesFromDto(
        episodes.body?.items,
        ref,
      );

      List<BaseItemDto> specialFeatures;
      try {
        specialFeatures = (await api.itemsItemIdSpecialFeaturesGet(itemId: seriesModel.id)).body ?? [];
      } on Exception catch (e, s) {
        specialFeatures = [];
        log("Failed to get special features for series id ${seriesModel.id} due to $e",
            level: logging.Level.WARNING.value, error: e, stackTrace: s);
      }
      if (!mounted || fetchId != _fetchId) return response;

      final episodesCanDownload = newEpisodes.any((episode) => episode.canDownload == true);

      final updatedSeasons = SeasonModel.seasonsFromDto(seasons.body?.items, ref).map(
        (element) {
          final seasonEpisodes = newEpisodes.where((episode) => episode.season == element.season).toList();
          final unPlayedCount = seasonEpisodes
              .where((episode) =>
                  episode.status == EpisodeStatus.available && episode.userData.played == false)
              .length;
          final seasonCanDownload = seasonEpisodes.any((episode) => episode.canDownload == true);
          return element.copyWith(
            canDownload: seasonCanDownload,
            episodes: seasonEpisodes,
            userData: UserData(
              unPlayedItemCount: unPlayedCount,
              played: seasonEpisodes.isNotEmpty && unPlayedCount == 0,
            ),
          );
        },
      ).toList();

      // Merge into current state so concurrent selectedEpisode/episode updates are preserved.
      state = (state ?? baseState).copyWith(
        seasons: updatedSeasons,
        specialFeatures: SpecialFeatureModel.specialFeaturesFromDto(specialFeatures, ref),
        canDownload: episodesCanDownload,
        availableEpisodes: newEpisodes,
      );

      List<ItemBaseModel> relatedItems = state?.related ?? baseState.related;
      try {
        final related = await ref.read(relatedUtilityProvider).relatedContent(seriesModel.id);
        if (related.body != null) {
          relatedItems = related.body!;
        }
      } catch (e) {
        log("Error fetching related series for ${seriesModel.id}: $e");
      }
      if (!mounted || fetchId != _fetchId) return response;

      List<SeerrDashboardPosterModel> seerrRelated = state?.seerrRelated ?? const [];
      List<SeerrDashboardPosterModel> seerrRecommended = state?.seerrRecommended ?? const [];
      String? seerrUrl = state?.overview.seerrUrl;

      final seerrCreds = ref.read(userProvider)?.seerrCredentials;
      final isOffline = ref.read(offlineStateProvider);
      if (SeerrHelpers.isConfigured(seerrCreds) && !isOffline) {
        final tmdbId = (state ?? baseState).tmdbId;
        if (tmdbId != null) {
          try {
            final seerr = ref.read(seerrApiProvider);
            final fetchedRelated = await seerr.discoverRelatedSeries(tmdbId: tmdbId);
            final fetchedRecommended = await seerr.discoverRecommendedSeries(tmdbId: tmdbId);
            final seerrPoster = await seerr.fetchDashboardPosterFromIds(
              tmdbId: tmdbId,
              mediaType: SeerrMediaType.tvshow,
            );
            if (!mounted || fetchId != _fetchId) return response;
            seerrRelated = fetchedRelated;
            seerrRecommended = fetchedRecommended;
            final status = seerrPoster?.mediaInfo?.mediaStatus;
            if (status != null && status != SeerrMediaStatus.unknown) {
              seerrUrl = SeerrHelpers.buildWebUrl(seerrCreds, 'tv/$tmdbId');
            }
          } catch (e) {
            log("Error fetching Seerr details for series ${seriesModel.id}: $e");
          }
        }
      } else if (!SeerrHelpers.isConfigured(seerrCreds)) {
        seerrRelated = const [];
        seerrRecommended = const [];
        seerrUrl = null;
      }
      if (!mounted || fetchId != _fetchId) return response;

      final current = state ?? baseState;
      state = current.copyWith(
        related: relatedItems,
        seerrRelated: seerrRelated,
        seerrRecommended: seerrRecommended,
        overview: current.overview.copyWith(
          seerrUrl: seerrUrl,
        ),
      );
      return response;
    } catch (e) {
      log("Error fetching series details: $e");
      return null;
    }
  }

  void updateEpisodeInfo(EpisodeModel episode) {
    final current = state;
    if (current == null) return;

    final availableEpisodes = current.availableEpisodes;
    List<EpisodeModel>? updatedAvailable;
    if (availableEpisodes != null) {
      final index = availableEpisodes.indexWhere((e) => e.id == episode.id);
      if (index >= 0) {
        updatedAvailable = List<EpisodeModel>.of(availableEpisodes);
        updatedAvailable[index] = episode;
      }
    }

    final updatedSeasons = current.seasons?.map((season) {
      final epIndex = season.episodes.indexWhere((e) => e.id == episode.id);
      if (epIndex < 0) return season;
      final newSeasonEpisodes = List<EpisodeModel>.of(season.episodes);
      newSeasonEpisodes[epIndex] = episode;
      return season.copyWith(episodes: newSeasonEpisodes);
    }).toList();

    state = current.copyWith(
      availableEpisodes: updatedAvailable ?? current.availableEpisodes,
      seasons: updatedSeasons ?? current.seasons,
      selectedEpisode: current.selectedEpisode?.id == episode.id ? episode : current.selectedEpisode,
    );
  }

  void setCurrentEpisode(EpisodeModel? episodeModel) {
    state = state?.copyWith(selectedEpisode: episodeModel);
  }
}
