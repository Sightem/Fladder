import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/movie_model.dart';
import 'package:fladder/models/items/overview_model.dart';
import 'package:fladder/models/items/series_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';

part 'person_model.mapper.dart';

@MappableClass()
class PersonModel extends ItemBaseModel with PersonModelMappable {
  final DateTime? dateOfBirth;
  final List<String> birthPlace;
  final Map<String, dynamic>? providerIds;
  final List<MovieModel> movies;
  final List<SeriesModel> series;
  final List<SeerrDashboardPosterModel> seerrMovies;
  final List<SeerrDashboardPosterModel> seerrSeries;
  const PersonModel({
    this.dateOfBirth,
    required this.birthPlace,
    this.providerIds,
    required this.movies,
    required this.series,
    this.seerrMovies = const [],
    this.seerrSeries = const [],
    required super.name,
    required super.id,
    required super.overview,
    required super.parentId,
    required super.playlistId,
    required super.images,
    required super.childCount,
    required super.primaryRatio,
    required super.userData,
    super.canDownload,
    super.canDelete,
    super.jellyType,
  });

  static PersonModel fromBaseDto(BaseItemDto item, Ref? ref) {
    return PersonModel(
      name: item.name ?? "",
      id: item.id ?? "",
      childCount: item.childCount,
      overview: OverviewModel.fromBaseItemDto(item, ref),
      userData: UserData.fromDto(item.userData),
      parentId: item.parentId,
      playlistId: item.playlistItemId,
      images: ref != null ? ImagesData.fromBaseItem(item, ref, getOriginalSize: true) : null,
      primaryRatio: item.primaryImageAspectRatio,
      dateOfBirth: item.premiereDate,
      birthPlace: item.productionLocations ?? [],
      providerIds: item.providerIds,
      movies: [],
      series: [],
      seerrMovies: const [],
      seerrSeries: const [],
      jellyType: item.type,
    );
  }

  int? get age {
    final dob = dateOfBirth;
    if (dob == null) return null;
    final today = DateTime.now();
    var years = today.year - dob.year;
    if (today.month < dob.month || (today.month == dob.month && today.day < dob.day)) {
      years--;
    }
    return years < 0 ? null : years;
  }
}
