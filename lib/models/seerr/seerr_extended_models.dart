import 'package:material_ui/material_ui.dart';

import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_item_models.dart';
import 'package:fladder/seerr/seerr_models.dart';

enum SeerrIssueType {
  video(1, 'Video'),
  audio(2, 'Audio'),
  subtitle(3, 'Subtitle'),
  other(4, 'Other');

  const SeerrIssueType(this.value, this.label);

  final int value;
  final String label;

  static SeerrIssueType fromRaw(int? raw) {
    return switch (raw) {
      1 => SeerrIssueType.video,
      2 => SeerrIssueType.audio,
      3 => SeerrIssueType.subtitle,
      4 => SeerrIssueType.other,
      _ => SeerrIssueType.other,
    };
  }

  IconData get icon {
    return switch (this) {
      SeerrIssueType.video => IconsaxPlusLinear.video,
      SeerrIssueType.audio => IconsaxPlusLinear.volume_high,
      SeerrIssueType.subtitle => IconsaxPlusLinear.subtitle,
      SeerrIssueType.other => IconsaxPlusLinear.information,
    };
  }
}

enum SeerrIssueStatus {
  unknown(0, 'Unknown'),
  open(1, 'Open'),
  resolved(2, 'Resolved');

  const SeerrIssueStatus(this.value, this.label);

  final int value;
  final String label;

  static SeerrIssueStatus fromRaw(int? raw) {
    return switch (raw) {
      1 => SeerrIssueStatus.open,
      2 => SeerrIssueStatus.resolved,
      _ => SeerrIssueStatus.unknown,
    };
  }

  String get apiStatusPath {
    return switch (this) {
      SeerrIssueStatus.open => 'open',
      SeerrIssueStatus.resolved => 'resolved',
      SeerrIssueStatus.unknown => 'open',
    };
  }

  Color get color {
    return switch (this) {
      SeerrIssueStatus.open => Colors.orange,
      SeerrIssueStatus.resolved => Colors.green,
      SeerrIssueStatus.unknown => Colors.grey,
    };
  }
}

enum SeerrIssueFilter {
  all('all', 'All'),
  open('open', 'Open'),
  resolved('resolved', 'Resolved');

  const SeerrIssueFilter(this.value, this.label);

  final String value;
  final String label;
}

enum SeerrRequestFilterTab {
  all,
  pending,
  approved,
  available,
  mine;

  const SeerrRequestFilterTab();

  String get apiFilter {
    return switch (this) {
      SeerrRequestFilterTab.all => 'all',
      SeerrRequestFilterTab.pending => 'pending',
      SeerrRequestFilterTab.approved => 'approved',
      SeerrRequestFilterTab.available => 'available',
      SeerrRequestFilterTab.mine => 'all',
    };
  }
}

class SeerrIssueComment {
  final int? id;
  final String message;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final SeerrUserModel? user;

  const SeerrIssueComment({
    this.id,
    required this.message,
    this.createdAt,
    this.updatedAt,
    this.user,
  });

  factory SeerrIssueComment.fromJson(Map<String, dynamic> json) {
    final rawUser = json['user'];
    return SeerrIssueComment(
      id: (json['id'] as num?)?.toInt(),
      message: (json['message'] as String?) ?? '',
      createdAt: _parseDateTime(json['createdAt']),
      updatedAt: _parseDateTime(json['updatedAt']),
      user: rawUser is Map<String, dynamic> ? SeerrUserModel.fromJson(rawUser) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'message': message,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'user': user?.toJson(),
    };
  }
}

class SeerrIssue {
  final int id;
  final SeerrIssueType issueType;
  final SeerrIssueStatus status;
  final int problemSeason;
  final int problemEpisode;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final SeerrMedia? media;
  final SeerrUserModel? createdBy;
  final SeerrUserModel? modifiedBy;
  final List<SeerrIssueComment> comments;

  const SeerrIssue({
    required this.id,
    required this.issueType,
    required this.status,
    this.problemSeason = 0,
    this.problemEpisode = 0,
    this.createdAt,
    this.updatedAt,
    this.media,
    this.createdBy,
    this.modifiedBy,
    this.comments = const [],
  });

  bool get isOpen => status == SeerrIssueStatus.open;

  bool get isResolved => status == SeerrIssueStatus.resolved;

  String? get episodeScopeLabel {
    if (problemSeason <= 0 && problemEpisode <= 0) return null;
    if (problemSeason > 0 && problemEpisode > 0) {
      return 'S${problemSeason}E$problemEpisode';
    }
    if (problemSeason > 0) {
      return 'Season $problemSeason';
    }
    return 'Episode $problemEpisode';
  }

  factory SeerrIssue.fromJson(Map<String, dynamic> json) {
    final rawMedia = json['media'];
    final rawCreatedBy = json['createdBy'];
    final rawModifiedBy = json['modifiedBy'];
    final rawComments = json['comments'];

    final comments = rawComments is List<dynamic>
        ? rawComments.whereType<Map<String, dynamic>>().map(SeerrIssueComment.fromJson).toList()
        : const <SeerrIssueComment>[];

    return SeerrIssue(
      id: (json['id'] as num?)?.toInt() ?? 0,
      issueType: SeerrIssueType.fromRaw((json['issueType'] as num?)?.toInt()),
      status: SeerrIssueStatus.fromRaw((json['status'] as num?)?.toInt()),
      problemSeason: (json['problemSeason'] as num?)?.toInt() ?? 0,
      problemEpisode: (json['problemEpisode'] as num?)?.toInt() ?? 0,
      createdAt: _parseDateTime(json['createdAt']),
      updatedAt: _parseDateTime(json['updatedAt']),
      media: rawMedia is Map<String, dynamic> ? SeerrMedia.fromJson(rawMedia) : null,
      createdBy: rawCreatedBy is Map<String, dynamic> ? SeerrUserModel.fromJson(rawCreatedBy) : null,
      modifiedBy: rawModifiedBy is Map<String, dynamic> ? SeerrUserModel.fromJson(rawModifiedBy) : null,
      comments: comments,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'issueType': issueType.value,
      'status': status.value,
      'problemSeason': problemSeason,
      'problemEpisode': problemEpisode,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'media': media?.toJson(),
      'createdBy': createdBy?.toJson(),
      'modifiedBy': modifiedBy?.toJson(),
      'comments': comments.map((SeerrIssueComment comment) => comment.toJson()).toList(),
    };
  }

  SeerrIssue copyWith({
    int? id,
    SeerrIssueType? issueType,
    SeerrIssueStatus? status,
    int? problemSeason,
    int? problemEpisode,
    DateTime? createdAt,
    DateTime? updatedAt,
    SeerrMedia? media,
    SeerrUserModel? createdBy,
    SeerrUserModel? modifiedBy,
    List<SeerrIssueComment>? comments,
  }) {
    return SeerrIssue(
      id: id ?? this.id,
      issueType: issueType ?? this.issueType,
      status: status ?? this.status,
      problemSeason: problemSeason ?? this.problemSeason,
      problemEpisode: problemEpisode ?? this.problemEpisode,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      media: media ?? this.media,
      createdBy: createdBy ?? this.createdBy,
      modifiedBy: modifiedBy ?? this.modifiedBy,
      comments: comments ?? this.comments,
    );
  }
}

class SeerrIssuesResponse {
  final SeerrPageInfo? pageInfo;
  final List<SeerrIssue> results;

  const SeerrIssuesResponse({
    this.pageInfo,
    this.results = const [],
  });

  factory SeerrIssuesResponse.fromJson(Map<String, dynamic> json) {
    final rawPageInfo = json['pageInfo'];
    final rawResults = json['results'];
    return SeerrIssuesResponse(
      pageInfo: rawPageInfo is Map<String, dynamic> ? SeerrPageInfo.fromJson(rawPageInfo) : null,
      results: rawResults is List<dynamic>
          ? rawResults.whereType<Map<String, dynamic>>().map(SeerrIssue.fromJson).toList()
          : const <SeerrIssue>[],
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'pageInfo': pageInfo?.toJson(),
      'results': results.map((SeerrIssue issue) => issue.toJson()).toList(),
    };
  }
}

class SeerrIssueCount {
  final int total;
  final int video;
  final int audio;
  final int subtitles;
  final int others;
  final int open;
  final int closed;

  const SeerrIssueCount({
    this.total = 0,
    this.video = 0,
    this.audio = 0,
    this.subtitles = 0,
    this.others = 0,
    this.open = 0,
    this.closed = 0,
  });

  factory SeerrIssueCount.fromJson(Map<String, dynamic> json) {
    return SeerrIssueCount(
      total: (json['total'] as num?)?.toInt() ?? 0,
      video: (json['video'] as num?)?.toInt() ?? 0,
      audio: (json['audio'] as num?)?.toInt() ?? 0,
      subtitles: (json['subtitles'] as num?)?.toInt() ?? 0,
      others: (json['others'] as num?)?.toInt() ?? 0,
      open: (json['open'] as num?)?.toInt() ?? 0,
      closed: (json['closed'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'total': total,
      'video': video,
      'audio': audio,
      'subtitles': subtitles,
      'others': others,
      'open': open,
      'closed': closed,
    };
  }
}

class SeerrRequestCount {
  final int total;
  final int movie;
  final int tv;
  final int pending;
  final int approved;
  final int declined;
  final int processing;
  final int available;

  const SeerrRequestCount({
    this.total = 0,
    this.movie = 0,
    this.tv = 0,
    this.pending = 0,
    this.approved = 0,
    this.declined = 0,
    this.processing = 0,
    this.available = 0,
  });

  factory SeerrRequestCount.fromJson(Map<String, dynamic> json) {
    return SeerrRequestCount(
      total: (json['total'] as num?)?.toInt() ?? 0,
      movie: (json['movie'] as num?)?.toInt() ?? 0,
      tv: (json['tv'] as num?)?.toInt() ?? 0,
      pending: (json['pending'] as num?)?.toInt() ?? 0,
      approved: (json['approved'] as num?)?.toInt() ?? 0,
      declined: (json['declined'] as num?)?.toInt() ?? 0,
      processing: (json['processing'] as num?)?.toInt() ?? 0,
      available: (json['available'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'total': total,
      'movie': movie,
      'tv': tv,
      'pending': pending,
      'approved': approved,
      'declined': declined,
      'processing': processing,
      'available': available,
    };
  }
}

class SeerrWatchlistItem {
  final int tmdbId;
  final SeerrMediaType mediaType;
  final String title;
  final String? posterPath;
  final String? backdropPath;
  final String? releaseDate;
  final String? overview;
  final SeerrMediaInfo? mediaInfo;

  const SeerrWatchlistItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    this.posterPath,
    this.backdropPath,
    this.releaseDate,
    this.overview,
    this.mediaInfo,
  });

  factory SeerrWatchlistItem.fromJson(Map<String, dynamic> json) {
    final rawMediaInfo = json['mediaInfo'];
    final parsedMediaInfo = rawMediaInfo is Map<String, dynamic> ? SeerrMediaInfo.fromJson(rawMediaInfo) : null;

    final rawType = (json['mediaType'] as String?) ?? (json['type'] as String?);
    final SeerrMediaType resolvedType;
    if (rawType != null && rawType.isNotEmpty) {
      final normalized = rawType.toLowerCase();
      resolvedType = (normalized == 'tv' || normalized == 'tvshow' || normalized == 'show')
          ? SeerrMediaType.tvshow
          : SeerrMediaType.movie;
    } else if (json['firstAirDate'] != null || json['name'] != null || parsedMediaInfo?.tvdbId != null) {
      resolvedType = SeerrMediaType.tvshow;
    } else {
      resolvedType = SeerrMediaType.movie;
    }

    final resolvedId = (json['tmdbId'] as num?)?.toInt() ??
        (json['id'] as num?)?.toInt() ??
        parsedMediaInfo?.tmdbId ??
        0;

    final resolvedTitle = (json['title'] as String?) ??
        (json['name'] as String?) ??
        (json['originalTitle'] as String?) ??
        (json['originalName'] as String?) ??
        '';

    final resolvedDate = (json['releaseDate'] as String?) ??
        (json['firstAirDate'] as String?) ??
        (json['release_date'] as String?) ??
        (json['first_air_date'] as String?);

    return SeerrWatchlistItem(
      tmdbId: resolvedId,
      mediaType: resolvedType,
      title: resolvedTitle,
      posterPath: (json['posterPath'] as String?) ?? (json['poster_path'] as String?),
      backdropPath: (json['backdropPath'] as String?) ?? (json['backdrop_path'] as String?),
      releaseDate: resolvedDate,
      overview: json['overview'] as String?,
      mediaInfo: parsedMediaInfo,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'tmdbId': tmdbId,
      'mediaType': mediaType == SeerrMediaType.tvshow ? 'tv' : 'movie',
      'title': title,
      'posterPath': posterPath,
      'backdropPath': backdropPath,
      'releaseDate': releaseDate,
      'overview': overview,
      'mediaInfo': mediaInfo?.toJson(),
    };
  }

  SeerrDashboardPosterModel toPosterModel() {
    final isTv = mediaType == SeerrMediaType.tvshow;
    final keyPrefix = isTv ? 'tmdb_tv_$tmdbId' : 'tmdb_movie_$tmdbId';
    final id = isTv ? 'tmdb:tv:$tmdbId' : 'tmdb:movie:$tmdbId';

    String? releaseYear;
    if (releaseDate != null && releaseDate!.isNotEmpty) {
      releaseYear = releaseDate!.split('-').first;
    }

    return SeerrDashboardPosterModel(
      id: id,
      type: mediaType,
      tmdbId: tmdbId,
      jellyfinItemId: mediaInfo?.primaryJellyfinMediaId,
      title: title,
      overview: overview ?? '',
      images: ImagesData(
        primary: tmdbPrimaryImage(keyPrefix: keyPrefix, posterPath: posterPath),
        backDrop: tmdbBackdropImages(keyPrefix: keyPrefix, backdropPath: backdropPath),
      ),
      mediaStatus: mediaInfo?.mediaStatus ?? SeerrMediaStatus.unknown,
      mediaInfo: mediaInfo,
      releaseYear: releaseYear,
    );
  }
}

class SeerrWatchlistResponse {
  final int page;
  final int totalPages;
  final int totalResults;
  final List<SeerrWatchlistItem> results;

  const SeerrWatchlistResponse({
    this.page = 1,
    this.totalPages = 1,
    this.totalResults = 0,
    this.results = const [],
  });

  factory SeerrWatchlistResponse.fromJson(Map<String, dynamic> json) {
    final rawResults = json['results'];
    return SeerrWatchlistResponse(
      page: (json['page'] as num?)?.toInt() ?? 1,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 1,
      totalResults: (json['totalResults'] as num?)?.toInt() ?? 0,
      results: rawResults is List<dynamic>
          ? rawResults
              .whereType<Map<String, dynamic>>()
              .map(SeerrWatchlistItem.fromJson)
              .where((SeerrWatchlistItem item) => item.tmdbId > 0)
              .toList()
          : const <SeerrWatchlistItem>[],
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'page': page,
      'totalPages': totalPages,
      'totalResults': totalResults,
      'results': results.map((SeerrWatchlistItem item) => item.toJson()).toList(),
    };
  }
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw);
  }
  return null;
}
