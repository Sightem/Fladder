import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:path/path.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/item_shared_models.dart';
import 'package:fladder/models/items/media_segments_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/photos_model.dart';
import 'package:fladder/models/items/trick_play_model.dart';
import 'package:fladder/models/syncing/transcode_download_model.dart';
import 'package:fladder/util/localization_helper.dart';

part 'sync_item.freezed.dart';

@Freezed(copyWith: true)
abstract class SyncedItem with _$SyncedItem {
  const SyncedItem._();

  factory SyncedItem({
    required String id,
    @Default(false) bool syncing,
    String? parentId,
    required String userId,
    String? path,
    @Default(false) bool markedForDelete,
    String? sortName,
    int? fileSize,
    String? videoFileName,
    MediaSegmentsModel? mediaSegments,
    TrickPlayModel? fTrickPlayModel,
    ImagesData? fImages,
    @Default([]) List<Chapter> fChapters,
    @Default([]) List<SubStreamModel> subtitles,
    @Default(false) bool unSyncedData,
    @UserDataJsonSerializer() UserData? userData,
    TranscodeDownloadModel? transcodeDownloadModel,
    // ignore: invalid_annotation_target
    @JsonKey(includeFromJson: false, includeToJson: false) ItemBaseModel? itemModel,
  }) = _SyncItem;

  static String trickPlayPath = "TrickPlay";
  static String chaptersPath = "Chapters";

  List<Chapter> get chapters => fChapters.map((e) {
        if (e.imageUrl.isEmpty ||
            e.imageUrl.startsWith('http://') ||
            e.imageUrl.startsWith('https://') ||
            path == null ||
            path!.isEmpty) {
          return e;
        }
        return e.copyWith(imageUrl: joinAll([path!, e.imageUrl]));
      }).toList();

  ImagesData? get images => fImages?.copyWith(
        primary: () => fImages?.primary?.copyWith(path: joinAll(["$path", "${fImages?.primary?.path}"])),
        logo: () => fImages?.logo?.copyWith(path: joinAll(["$path", "${fImages?.logo?.path}"])),
        backDrop: () => fImages?.backDrop?.map((e) => e.copyWith(path: joinAll(["$path", (e.path)]))).toList(),
      );

  TrickPlayModel? get trickPlayModel => fTrickPlayModel?.copyWith(
      images: fTrickPlayModel?.images
              .map(
                (trickPlayPath) => joinAll(["$path", trickPlayPath]),
              )
              .toList() ??
          []);

  File get dataFile => File(joinAll([path ?? "", "data.json"]));
  File get overlayFile => File(joinAll([path ?? "", "overlay.json"]));
  File get lyricsFile => File(joinAll([path ?? "", "lyrics.json"]));

  Future<List<String>> getPlaylistChildIdsAsync() async {
    if (path == null || path!.isEmpty || !overlayFile.existsSync()) return [];
    try {
      final content = await overlayFile.readAsString();
      final overlay = jsonDecode(content);
      if (overlay is! Map<String, dynamic>) return [];
      final ids = overlay['playlistChildIds'];
      if (ids is List) return ids.whereType<String>().toList();
    } catch (_) {}
    return [];
  }

  bool get isTranscoded {
    if (path == null || path!.isEmpty || !overlayFile.existsSync()) return false;
    try {
      final overlay = jsonDecode(overlayFile.readAsStringSync());
      return overlay is Map<String, dynamic> && overlay['isTranscoded'] == true;
    } catch (e) {
      log('Corrupt overlay.json for synced item $id: $e');
      return false;
    }
  }

  LyricDto? get lyrics {
    if (path == null || path!.isEmpty || !lyricsFile.existsSync()) return null;
    try {
      return LyricDto.fromJson(jsonDecode(lyricsFile.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  BaseItemDto? get data {
    if (path == null || path!.isEmpty || !dataFile.existsSync()) return null;
    try {
      final decoded = jsonDecode(dataFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      BaseItemDto dto = BaseItemDto.fromJson(decoded);
      if (overlayFile.existsSync()) {
        try {
          final overlay = jsonDecode(overlayFile.readAsStringSync());
          if (overlay is Map<String, dynamic>) {
            dto = _applyOverlay(dto, overlay);
          }
        } catch (e) {
          log('Ignoring corrupt overlay.json for synced item $id: $e');
        }
      }
      return dto.copyWith(
        userData: UserData.toDto(userData),
        path: _hasValidVideoFilePath && videoFile.existsSync() ? videoFile.path : '',
      );
    } catch (e) {
      log('Corrupt data.json for synced item $id: $e');
      return null;
    }
  }

  static BaseItemDto _applyOverlay(BaseItemDto dto, Map<String, dynamic> overlay) {
    final container = overlay['container'] as String?;
    final mediaSources = overlay['mediaSources'] as List<dynamic>?;

    return dto.copyWith(
      container: container ?? dto.container,
      mediaSources: mediaSources != null
          ? mediaSources.map((e) => MediaSourceInfo.fromJson(e as Map<String, dynamic>)).toList()
          : dto.mediaSources,
    );
  }

  bool get _hasValidVideoFilePath =>
      path != null && path!.isNotEmpty && videoFileName != null && videoFileName!.isNotEmpty;

  Directory get trickPlayDirectory => Directory(joinAll([path ?? "", trickPlayPath]));
  File get videoFile => _hasValidVideoFilePath ? File(joinAll([path!, videoFileName!])) : File('');
  Directory get directory => Directory(path ?? "");

  TaskStatus get status => switch (_hasValidVideoFilePath && videoFile.existsSync()) {
        true => TaskStatus.complete,
        _ => TaskStatus.notFound,
      };

  double get totalProgress => 0.0;

  bool get hasVideoFile => videoFileName?.isNotEmpty == true && ((fileSize ?? 0) > 0 || itemModel is PhotoModel);

  TaskStatus get anyStatus {
    return TaskStatus.notFound;
  }

  Future<bool> deleteDatFiles(Ref ref) async {
    bool success = true;
    final baseDirPath = path;
    final subtitleFiles = <File>[];
    if (baseDirPath != null && baseDirPath.isNotEmpty) {
      final normalizedBase = normalize(absolute(baseDirPath));
      for (final sub in subtitles) {
        final subPath = sub.url;
        if (subPath != null && subPath.isNotEmpty && !subPath.startsWith('http://') && !subPath.startsWith('https://')) {
          final normalizedSub = normalize(absolute(subPath));
          if (isWithin(normalizedBase, normalizedSub)) {
            subtitleFiles.add(File(normalizedSub));
          }
        }
      }
    }
    for (final entity in [
      if (_hasValidVideoFilePath) videoFile,
      overlayFile,
      lyricsFile,
      ...subtitleFiles,
      Directory(joinAll([directory.path, trickPlayPath])),
      Directory(joinAll([directory.path, chaptersPath])),
    ]) {
      try {
        if (entity is File) {
          if (entity.existsSync()) await entity.delete();
        } else if (entity is Directory) {
          if (entity.existsSync()) await entity.delete(recursive: true);
        }
      } catch (e) {
        log('Failed to delete ${entity.path} for item $id: $e');
        success = false;
      }
    }
    return success;
  }

  Future<int> get getDirSize async {
    if (path == null || path!.isEmpty || !await directory.exists()) return 0;
    var dirSize = 0;
    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) continue;
      try {
        dirSize += await entity.length();
      } catch (_) {}
    }
    return dirSize;
  }

  ItemBaseModel? createItemModel(Ref? ref) {
    if (path == null || path!.isEmpty || !dataFile.existsSync()) return null;
    try {
      final decoded = jsonDecode(dataFile.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      BaseItemDto itemDto = BaseItemDto.fromJson(decoded);
      if (overlayFile.existsSync()) {
        try {
          final overlay = jsonDecode(overlayFile.readAsStringSync());
          if (overlay is Map<String, dynamic>) {
            itemDto = _applyOverlay(itemDto, overlay);
          }
        } catch (e) {
          log('Ignoring corrupt overlay.json while building model for $id: $e');
        }
      }
      final itemModel = ItemBaseModel.fromBaseDto(itemDto, ref);
      if (itemModel is PhotoModel) {
        final hasLocalFile = _hasValidVideoFilePath && videoFile.existsSync();
        final ImagesData? fullImages = switch (itemModel.internalType) {
          FladderItemType.photo when hasLocalFile => (images ?? ImagesData()).copyWith(
              primary: () => (images?.primary ?? ImageData(key: id)).copyWith(path: videoFile.path),
            ),
          _ when hasLocalFile => images,
          _ => itemModel.images,
        };
        return itemModel.copyWith(
          thumbnail: images ?? itemModel.thumbnail,
          images: fullImages,
          userData: userData,
        );
      }
      return itemModel.copyWith(
        images: images,
        userData: userData,
      );
    } catch (e) {
      log('Corrupt data.json while building model for $id: $e');
      return null;
    }
  }
}

extension StatusExtension on TaskStatus {
  IconData get icon => switch (this) {
        TaskStatus.enqueued => IconsaxPlusLinear.calendar_circle,
        TaskStatus.running => IconsaxPlusLinear.arrow_down_1,
        TaskStatus.complete => IconsaxPlusLinear.tick_circle,
        TaskStatus.notFound => IconsaxPlusLinear.warning_2,
        TaskStatus.failed => IconsaxPlusLinear.tag_cross,
        TaskStatus.canceled => IconsaxPlusLinear.tag_cross,
        TaskStatus.waitingToRetry => IconsaxPlusLinear.clock,
        TaskStatus.paused => IconsaxPlusLinear.pause_circle,
      };

  Color color(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    return isDarkMode
        ? switch (this) {
            TaskStatus.enqueued => Colors.blueAccent,
            TaskStatus.running => Colors.greenAccent,
            TaskStatus.complete => Colors.limeAccent,
            TaskStatus.notFound => const Color.fromARGB(255, 221, 135, 23),
            TaskStatus.canceled || TaskStatus.failed => Theme.of(context).colorScheme.error,
            TaskStatus.waitingToRetry => Colors.yellowAccent,
            TaskStatus.paused => Colors.tealAccent,
          }
        : switch (this) {
            TaskStatus.enqueued => Colors.blue,
            TaskStatus.running => Colors.green,
            TaskStatus.complete => Colors.lime,
            TaskStatus.notFound => const Color.fromARGB(255, 221, 135, 23),
            TaskStatus.canceled || TaskStatus.failed => Theme.of(context).colorScheme.error,
            TaskStatus.waitingToRetry => Colors.yellow,
            TaskStatus.paused => Colors.teal,
          };
  }

  String name(BuildContext context) => switch (this) {
        TaskStatus.enqueued => context.localized.syncStatusEnqueued,
        TaskStatus.running => context.localized.syncStatusRunning,
        TaskStatus.complete => context.localized.syncStatusSynced,
        TaskStatus.notFound => context.localized.syncStatusNotFound,
        TaskStatus.failed => context.localized.syncStatusFailed,
        TaskStatus.canceled => context.localized.syncStatusCanceled,
        TaskStatus.waitingToRetry => context.localized.syncStatusWaitingToRetry,
        TaskStatus.paused => context.localized.syncStatusPaused,
      };
}
