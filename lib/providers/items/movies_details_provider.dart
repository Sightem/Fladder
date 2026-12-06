import 'dart:developer';

import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart' as logging;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/movie_model.dart';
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

part 'movies_details_provider.g.dart';

@riverpod
class MovieDetails extends _$MovieDetails {
  JellyService get api => ref.read(jellyApiProvider);
  int _fetchId = 0;

  @override
  MovieModel? build(String arg) {
    ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
    return null;
  }

  @override
  bool updateShouldNotify(MovieModel? previous, MovieModel? next) => !identical(previous, next);

  Future<Response?> fetchDetails(ItemBaseModel item) async {
    final fetchId = ++_fetchId;
    try {
      if (item is MovieModel) {
        state = state ?? item;
      }
      final response = await api.usersUserIdItemsItemIdGet(itemId: item.id);
      if (!ref.mounted || fetchId != _fetchId) return null;
      final fetched = response.body;
      if (fetched is! MovieModel) return null;

      final previousState = state;
      final newState = fetched.copyWith(
        related: previousState?.related ?? const [],
        seerrRelated: previousState?.seerrRelated ?? const [],
        seerrRecommended: previousState?.seerrRecommended ?? const [],
        specialFeatures: previousState?.specialFeatures ?? const [],
      );

      state = newState;

      List<BaseItemDto> specialFeatures;
      try {
        specialFeatures = (await api.itemsItemIdSpecialFeaturesGet(itemId: item.id)).body ?? [];
      } on Exception catch (e, s) {
        specialFeatures = [];
        log("Failed to get special features for movie id ${item.id} due to $e",
            level: logging.Level.WARNING.value, error: e, stackTrace: s);
      }
      if (!ref.mounted || fetchId != _fetchId) return null;

      List<ItemBaseModel> relatedItems = state?.related ?? newState.related;
      try {
        final related = await ref.read(relatedUtilityProvider).relatedContent(item.id);
        if (related.body != null) {
          relatedItems = related.body!;
        }
      } catch (e) {
        log("Error fetching related movies for ${item.id}: $e");
      }
      if (!ref.mounted || fetchId != _fetchId) return null;

      final List<SpecialFeatureModel> specialFeatureModel =
          SpecialFeatureModel.specialFeaturesFromDto(specialFeatures, ref).toList();

      state = (state ?? newState).copyWith(
        related: relatedItems,
        specialFeatures: specialFeatureModel,
      );

      List<SeerrDashboardPosterModel> seerrRelated = state?.seerrRelated ?? const [];
      List<SeerrDashboardPosterModel> seerrRecommended = state?.seerrRecommended ?? const [];
      String? seerrUrl = state?.overview.seerrUrl;

      final seerrCreds = ref.read(userProvider)?.seerrCredentials;
      final isOffline = ref.read(offlineStateProvider);
      if (SeerrHelpers.isConfigured(seerrCreds) && !isOffline && newState.type != FladderItemType.musicVideo) {
        final tmdbId = newState.tmdbId;
        if (tmdbId != null) {
          try {
            final seerr = ref.read(seerrApiProvider);
            final fetchedRelated = await seerr.discoverRelatedMovies(tmdbId: tmdbId);
            final fetchedRecommended = await seerr.discoverRecommendedMovies(tmdbId: tmdbId);
            final seerrPoster = await seerr.fetchDashboardPosterFromIds(
              tmdbId: tmdbId,
              mediaType: SeerrMediaType.movie,
            );
            if (!ref.mounted || fetchId != _fetchId) return null;
            seerrRelated = fetchedRelated;
            seerrRecommended = fetchedRecommended;
            final status = seerrPoster?.mediaInfo?.mediaStatus;
            if (status != null && status != SeerrMediaStatus.unknown) {
              seerrUrl = SeerrHelpers.buildWebUrl(seerrCreds, 'movie/$tmdbId');
            }
          } catch (e) {
            log("Error fetching Seerr details for movie ${item.id}: $e");
          }
        }
      } else if (!SeerrHelpers.isConfigured(seerrCreds)) {
        seerrRelated = const [];
        seerrRecommended = const [];
        seerrUrl = null;
      }

      if (!ref.mounted || fetchId != _fetchId) return null;
      final current = state ?? newState;
      state = current.copyWith(
        related: relatedItems,
        seerrRelated: seerrRelated,
        seerrRecommended: seerrRecommended,
        overview: current.overview.copyWith(
          seerrUrl: seerrUrl,
        ),
        specialFeatures: specialFeatureModel,
      );
      return response;
    } catch (e) {
      return null;
    }
  }

  void setMediaStreamHelper(MediaStreamsModel changed) {
    state = state?.copyWith(mediaStreams: changed);
  }
}
