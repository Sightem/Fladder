import 'dart:ui';

import 'package:freezed_annotation/freezed_annotation.dart';

part 'trick_play_model.freezed.dart';
part 'trick_play_model.g.dart';

@Freezed(copyWith: true)
abstract class TrickPlayModel with _$TrickPlayModel {
  factory TrickPlayModel({
    required int width,
    required int height,
    required int tileWidth,
    required int tileHeight,
    required int thumbnailCount,
    required Duration interval,
    @Default([]) List<String> images,
  }) = _TrickPlayModel;

  const TrickPlayModel._();

  int get imagesPerTile => tileWidth * tileHeight;

  String? getTile(Duration position) {
    if (interval.inMilliseconds <= 0 || tileWidth <= 0 || tileHeight <= 0 || thumbnailCount <= 0 || images.isEmpty) {
      return null;
    }
    final int currentIndex = (position.inMilliseconds ~/ interval.inMilliseconds).clamp(0, thumbnailCount - 1);
    final int indexOfTile = (currentIndex ~/ imagesPerTile).clamp(0, images.length - 1);
    return images.elementAtOrNull(indexOfTile);
  }

  Offset offset(Duration position) {
    if (interval.inMilliseconds <= 0 || tileWidth <= 0 || tileHeight <= 0 || thumbnailCount <= 0 || images.isEmpty) {
      return Offset.zero;
    }
    final int currentIndex = (position.inMilliseconds ~/ interval.inMilliseconds).clamp(0, thumbnailCount - 1);
    final int tileIndex = currentIndex % imagesPerTile;
    final int column = tileIndex % tileWidth;
    final int row = tileIndex ~/ tileWidth;
    return Offset(
      (width * column).toDouble(),
      (height * row).toDouble(),
    );
  }

  static Map<String, TrickPlayModel> toTrickPlayMap(Map<String, dynamic> map) {
    final Map<String, TrickPlayModel> newMap = {};
    if (map.isEmpty) return newMap;
    for (final entry in map.entries) {
      final firstValue = entry.value;
      if (firstValue is! Map) continue;
      for (final e in firstValue.entries) {
        final key = e.key;
        final info = e.value;
        if (key is! String || info is! Map) continue;
        newMap[key] = TrickPlayModel(
          width: (info['Width'] as num?)?.toInt() ?? 0,
          height: (info['Height'] as num?)?.toInt() ?? 0,
          tileWidth: (info['TileWidth'] as num?)?.toInt() ?? 0,
          tileHeight: (info['TileHeight'] as num?)?.toInt() ?? 0,
          thumbnailCount: (info['ThumbnailCount'] as num?)?.toInt() ?? 0,
          interval: Duration(milliseconds: (info['Interval'] as num?)?.toInt() ?? 0),
        );
      }
      if (newMap.isNotEmpty) break;
    }
    return newMap;
  }

  factory TrickPlayModel.fromJson(Map<String, dynamic> json) => _$TrickPlayModelFromJson(json);
}
