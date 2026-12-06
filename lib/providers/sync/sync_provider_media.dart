import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/images_models.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/items/trick_play_model.dart';
import 'package:fladder/models/syncing/sync_item.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/util/http_overrides_helper.dart';
import 'package:fladder/util/string_extensions.dart';

final http.Client _syncMediaClient = createFladderHttpClient(
  attachCustomHeadersForRegisteredOrigins: true,
);

/// Sanitizes a single server-supplied filename or path segment so it cannot
/// contain path separators, traversal markers (`..`/`.`), control characters,
/// or OS-invalid filename characters.
String sanitizeSyncPathSegment(String raw, {String fallback = 'item'}) {
  var name = raw.trim();
  if (name.isEmpty || name == '.' || name == '..') {
    return fallback;
  }
  name = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
  name = name.replaceAll(RegExp(r'\.{2,}'), '_');
  name = name.replaceAll(RegExp(r'[\. ]+$'), '');
  name = name.replaceAll(RegExp(r'^[\. ]+'), '');

  if (name.isEmpty || name == '.' || name == '..') {
    name = fallback;
  }
  if (name.length > 200) {
    name = name.substring(0, 200);
  }
  return name;
}

/// Returns whether [targetPath] resolves strictly inside [baseDir].
bool isSafePathWithin(String baseDir, String targetPath) {
  if (baseDir.isEmpty || targetPath.isEmpty) return false;
  final normalizedBase = path.normalize(path.absolute(baseDir));
  final normalizedTarget = path.normalize(path.absolute(targetPath));
  return path.isWithin(normalizedBase, normalizedTarget);
}

/// Resolves [rawSegment] inside [baseDir], sanitizing the segment and enforcing
/// [isSafePathWithin] before returning the resulting path.
String resolveSafeSyncPath(String baseDir, String rawSegment, {String fallback = 'item'}) {
  final safeSegment = sanitizeSyncPathSegment(rawSegment, fallback: fallback);
  final resolved = path.normalize(path.join(baseDir, safeSegment));
  if (!isSafePathWithin(baseDir, resolved)) {
    throw ArgumentError('Resolved sync path escapes base directory: $rawSegment');
  }
  return resolved;
}

extension SyncMediaHelpers on SyncNotifier {
  Future<List<SubStreamModel>> saveExternalSubtitles(List<SubStreamModel>? subtitles, SyncedItem item) async {
    if (subtitles == null) return [];

    final directory = item.directory;

    await directory.create(recursive: true);

    var index = 0;
    return Stream.fromIterable(subtitles).asyncMap((element) async {
      final currentIndex = index++;
      final canDownload = element.isExternal || (element.supportsExternalStream && element.url != null);
      if (canDownload && element.url != null) {
        try {
          final uri = Uri.tryParse(element.url!);
          if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
            return element;
          }
          final response = await _syncMediaClient.get(uri);
          if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
            final ext = sanitizeSyncPathSegment(subtitleExtension(element.codec), fallback: 'srt');
            final baseName = sanitizeSyncPathSegment(
              '${currentIndex}_${element.displayTitle}.${element.language}',
              fallback: 'subtitle_$currentIndex',
            );
            final filePath = resolveSafeSyncPath(directory.path, '$baseName.$ext', fallback: 'subtitle_$currentIndex.$ext');
            final file = File(filePath);
            await file.writeAsBytes(response.bodyBytes);
            return element.copyWith(
              url: () => file.path,
              isExternal: true,
            );
          }
        } catch (e) {
          log('Failed to download subtitle: ${element.displayTitle} - $e');
        }
      }
      return element;
    }).toList();
  }

  // Map codec to subtitle file extension, defaulting to .srt if unknown
  String subtitleExtension(String codec) {
    return switch (codec.toLowerCase()) {
      'ass' => 'ass',
      'ssa' => 'ssa',
      'subrip' || 'srt' => 'srt',
      'webvtt' || 'vtt' => 'vtt',
      'sub' || 'microdvd' => 'sub',
      'pgs' || 'pgssub' => 'sup',
      _ => 'srt',
    };
  }

  Future<TrickPlayModel?> saveTrickPlayData(ItemBaseModel? item, Directory saveDirectory) async {
    if (item == null) return null;
    final trickPlayData = await api.getTrickPlay(item: item, ref: ref);
    final images = trickPlayData?.body?.images;
    if (images == null || images.isEmpty) return null;

    final trickPlayDirectory = Directory(path.joinAll([saveDirectory.path, SyncedItem.trickPlayPath]));
    await trickPlayDirectory.create(recursive: true);
    final List<String> newStringList = [];

    for (var index = 0; index < images.length; index++) {
      final image = images[index];
      try {
        final uri = Uri.tryParse(image);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) continue;
        final http.Response response = await _syncMediaClient.get(uri);
        final fileName = "tile_$index.jpg";
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final Uint8List bytes = response.bodyBytes;
          final filePath = resolveSafeSyncPath(trickPlayDirectory.path, fileName, fallback: 'tile_$index.jpg');
          final newFile = File(filePath);
          await newFile.writeAsBytes(bytes);
          if (await newFile.exists()) {
            newStringList.add(path.joinAll([SyncedItem.trickPlayPath, fileName]));
          }
        }
      } catch (e) {
        log('Failed to download trickplay tile $index for ${item.id}: $e');
      }
    }
    return trickPlayData?.body?.copyWith(images: newStringList);
  }

  Future<ImagesData?> saveImageData(ImagesData? data, Directory saveDirectory) async {
    if (data == null) return data;
    if (!saveDirectory.existsSync()) return data;

    final primary = await urlDataToFileData(data.primary, saveDirectory, "primary.jpg");
    final logo = await urlDataToFileData(data.logo, saveDirectory, "logo.jpg");
    var backdropIndex = 0;
    final backdrops = await Stream.fromIterable(data.backDrop ?? <ImageData>[])
        .asyncMap((element) async {
          final idx = backdropIndex++;
          final safeKey = sanitizeSyncPathSegment(element.key, fallback: '$idx');
          return await urlDataToFileData(element, saveDirectory, "backdrop-$safeKey.jpg");
        })
        .toList();

    return data.copyWith(
      primary: () => primary,
      logo: () => logo,
      backDrop: () => backdrops.nonNulls.toList(),
    );
  }

  Future<List<Chapter>?> saveChapterImages(List<Chapter>? data, Directory itemPath) async {
    if (data == null) return data;
    if (!itemPath.existsSync()) return data;
    if (data.isEmpty) return data;
    final saveDirectory = Directory(path.joinAll([itemPath.path, SyncedItem.chaptersPath]));

    await saveDirectory.create(recursive: true);

    var index = 0;
    final saveChapters = await Stream.fromIterable(data).asyncMap((event) async {
      final currentIndex = index++;
      if (event.imageUrl.isEmpty) return event;

      final safeName = sanitizeSyncPathSegment(event.name.sanitizedFileName, fallback: 'chapter');
      final fileName = '${currentIndex}_$safeName.jpg';

      try {
        final uri = Uri.tryParse(event.imageUrl);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return event;
        final response = await _syncMediaClient.get(uri);
        if (response.statusCode != 200 || response.bodyBytes.isEmpty) return event;

        final filePath = resolveSafeSyncPath(saveDirectory.path, fileName, fallback: 'chapter_$currentIndex.jpg');
        final file = File(filePath);
        await file.parent.create(recursive: true);
        await file.writeAsBytes(response.bodyBytes);

        return event.copyWith(
          imageUrl: path.joinAll([SyncedItem.chaptersPath, fileName]),
        );
      } catch (e, stackTrace) {
        FladderSnack.showException(e, stackTrace: stackTrace);
        return event;
      }
    }).toList();

    return saveChapters.nonNulls.toList();
  }

  Future<ImageData?> urlDataToFileData(ImageData? data, Directory directory, String fileName) async {
    final sourceUrl = data?.path;
    if (sourceUrl == null || sourceUrl.isEmpty) return null;
    try {
      final uri = Uri.tryParse(sourceUrl);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return null;
      final response = await _syncMediaClient.get(uri);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;

      final safeName = sanitizeSyncPathSegment(fileName, fallback: 'image.jpg');
      final filePath = resolveSafeSyncPath(directory.path, safeName, fallback: 'image.jpg');
      final file = File(filePath);
      await file.writeAsBytes(response.bodyBytes);

      return data?.copyWith(path: safeName);
    } catch (e) {
      log('Failed to download sync image $fileName: $e');
      return null;
    }
  }
}
