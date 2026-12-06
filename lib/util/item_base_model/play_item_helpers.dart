import 'dart:async';
import 'dart:math' show Random, min;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:async/async.dart';
import 'package:auto_route/auto_route.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:square_progress_indicator/square_progress_indicator.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/album_model.dart';
import 'package:fladder/models/items/artist_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/models/items/channel_model.dart';
import 'package:fladder/models/items/photos_model.dart';
import 'package:fladder/models/items/playlist_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/playback/tv_playback_model.dart';
import 'package:fladder/models/video_stream_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/book_viewer_provider.dart';
import 'package:fladder/providers/items/book_details_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/book_viewer/book_viewer_screen.dart';
import 'package:fladder/screens/library_search/widgets/library_play_options_.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/list_extensions.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/refresh_state.dart';
import 'package:fladder/widgets/full_screen_helpers/full_screen_wrapper.dart';

part 'play_playlist_helpers.dart';

extension BookBaseModelExtension on BookModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int? currentPage,
    StateNotifierProvider<BookDetailsProviderNotifier, BookProviderModel>? provider,
    BuildContext? parentContext,
  }) async {
    if (kIsWeb) {
      FladderSnack.show(context.localized.unableToPlayBooksOnWeb, context: context);
      return;
    }
    if (this == null) {
      return;
    }
    var newProvider = provider;

    if (newProvider == null) {
      newProvider = bookDetailsProvider(this?.id ?? "");
      await ref.read(bookDetailsProvider(this?.id ?? "").notifier).fetchDetails(this!);
    }

    ref.read(bookViewerProvider.notifier).fetchBook(this);
    await openBookViewer(
      context,
      newProvider,
      initialPage: currentPage ?? this?.currentPage,
    );
    parentContext?.refreshData();
    if (context.mounted) {
      await context.refreshData();
    }
  }
}

extension PhotoAlbumExtension on PhotoAlbumModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int? currentPage,
    StateNotifierProvider<BookDetailsProviderNotifier, BookProviderModel>? provider,
    BuildContext? parentContext,
  }) async {
    final albumModel = this;
    if (albumModel == null) return;

    final api = ref.read(jellyApiProvider);
    final op = CancelableOperation.fromFuture(api.itemsGet(
        parentId: albumModel.id,
        includeItemTypes: FladderItemType.galleryItem.map((e) => e.dtoKind).expand((e) => e).toList(),
        recursive: true));

    final loadingHandle = _showLoadingIndicator(context, albumModel, op);

    final getChildItems = await () async {
      try {
        return await op.valueOrCancellation(null);
      } catch (_) {
        return null;
      } finally {
        loadingHandle.dismiss();
      }
    }();
    if (loadingHandle.isCanceled || getChildItems == null) {
      if (!loadingHandle.isCanceled && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final photos = getChildItems.body?.items.whereType<PhotoModel>() ?? [];

    if (photos.isEmpty || !context.mounted) {
      return;
    }

    await context.pushRoute(PhotoViewerRoute(
      items: photos.toList(),
    ));

    if (context.mounted) {
      await context.refreshData();
    }
    return;
  }
}

extension ChannelModelExtension on ChannelModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int? currentPage,
    StateNotifierProvider<BookDetailsProviderNotifier, BookProviderModel>? provider,
    BuildContext? parentContext,
  }) async {
    if (this == null || _isStartingVideoPlayback) return;
    _isStartingVideoPlayback = true;
    _LoadingDialogHandle? loadingHandle;
    try {
      final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
            context,
            this,
            forcedPlaybackType: PlaybackType.tv,
            showPlaybackOptions: false,
            startPosition: Duration.zero,
          ));

      loadingHandle = _showLoadingIndicator(context, this!, op);

      final PlaybackModel? model;
      try {
        model = await op.valueOrCancellation(null);
      } catch (_) {
        loadingHandle.dismiss();
        if (!loadingHandle.isCanceled && context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      if (loadingHandle.isCanceled || model == null) {
        loadingHandle.dismiss();
        if (!loadingHandle.isCanceled && context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      if (model is! TvPlaybackModel) {
        loadingHandle.dismiss();
        if (context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      await _playVideo(
        context,
        startPosition: Duration.zero,
        current: model.copyWith(
          channel: this,
        ),
        ref: ref,
        loadingHandle: loadingHandle,
        onBeforeOpenPlayer: () => _isStartingVideoPlayback = false,
      );
    } finally {
      loadingHandle?.dismiss();
      _isStartingVideoPlayback = false;
    }
  }
}

extension AudioModelAudioPlayback on AudioModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final audio = this;
    if (audio == null) return;

    final queue = await _fetchAudioTrackQueue(audio, ref);
    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    final currentIndex = queue.indexWhere((element) => element.id == audio.id).clamp(0, queue.length - 1);
    final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
          context.mounted ? context : null,
          audio,
          libraryQueue: queue,
          showPlaybackOptions: showPlaybackOption,
          startPosition: startPosition,
        ));

    final model = await op.valueOrCancellation(null);
    if (op.isCanceled || model == null) {
      if (!op.isCanceled && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

    await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
          model,
          queue,
          currentIndex,
          actualStartPosition,
        );
  }
}

extension PlayQueueSource on PlaybackQueueSource? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final queueSource = this;
    if (queueSource == null) return;

    final queue = await queueSource.fetchQueue(ref.read);
    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
          context.mounted ? context : null,
          queue.firstOrNull,
          libraryQueue: queue,
          queueSource: queueSource,
          showPlaybackOptions: showPlaybackOption,
          startPosition: startPosition,
        ));

    final model = await op.valueOrCancellation(null);
    if (op.isCanceled || model == null) {
      if (!op.isCanceled && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final currentIndex = queue.indexWhere((element) => element.id == model.item.id).clamp(0, queue.length - 1);
    final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

    await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
          model,
          queue,
          currentIndex,
          actualStartPosition,
        );
  }
}

extension ArtistModelLatestTracksPlayback on ArtistModel? {
  Future<void> playLatestTracks(
    BuildContext context,
    WidgetRef ref, {
    AudioModel? startTrack,
    Duration? startPosition,
    bool showPlaybackOption = false,
    bool? shuffleEnabled,
  }) async {
    final artist = this;
    if (artist == null) return;

    if (shuffleEnabled != null) {
      ref.read(mediaPlaybackProvider.notifier).update((s) => s.copyWith(shuffleEnabled: shuffleEnabled));
    }

    final queueSource = ArtistCatalogQueueSource(artistId: artist.id, limit: 300);
    final queue = await queueSource.fetchQueue(ref.read);

    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    final selectedItem = startTrack != null
        ? queue.firstWhereOrNull((element) => element.id == startTrack.id) ?? queue.first
        : (shuffleEnabled == true && queue.length > 1)
            ? queue[Random().nextInt(queue.length)]
            : queue.first;
    final currentIndex = queue.indexWhere((element) => element.id == selectedItem.id).clamp(0, queue.length - 1);

    final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
          context.mounted ? context : null,
          selectedItem,
          libraryQueue: queue,
          queueSource: queueSource,
          showPlaybackOptions: showPlaybackOption,
          startPosition: startPosition,
        ));

    final model = await op.valueOrCancellation(null);
    if (op.isCanceled || model == null) {
      if (!op.isCanceled && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

    await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
          model,
          queue,
          currentIndex,
          actualStartPosition,
        );
  }
}

extension AudioModelListPlayback on List<AudioModel> {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    if (isEmpty) return;

    final queue = cast<ItemBaseModel>().toList();

    final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
          context,
          queue.first,
          libraryQueue: queue,
          showPlaybackOptions: showPlaybackOption,
          startPosition: startPosition,
        ));

    final model = await op.valueOrCancellation(null);
    if (op.isCanceled || model == null) {
      if (!op.isCanceled && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

    await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
          model,
          queue,
          0,
          actualStartPosition,
        );
  }
}

extension AlbumModelInstantMixPlayback on AlbumModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final album = this;
    if (album == null) return;

    final queue = await _fetchAlbumQueue(album, ref);
    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
          context.mounted ? context : null,
          queue.first,
          libraryQueue: queue,
          showPlaybackOptions: showPlaybackOption,
          startPosition: startPosition,
        ));

    final model = await op.valueOrCancellation(null);
    if (op.isCanceled || model == null) {
      if (!op.isCanceled && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
      return;
    }

    final currentIndex = queue.indexWhere((element) => element.id == model.item.id).clamp(0, queue.length - 1);
    final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

    await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
          model,
          queue,
          currentIndex,
          actualStartPosition,
        );
  }

  Future<void> playInstantMix(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final album = this;
    if (album == null) return;

    await _playInstantMix(
      context,
      ref,
      queueSource: AlbumInstantMixQueueSource(albumId: album.id, limit: 50),
      startPosition: startPosition,
      showPlaybackOption: showPlaybackOption,
    );
  }

  Future<void> addToQueue(BuildContext context, WidgetRef ref) async {
    final album = this;
    if (album == null) return;

    final queue = await _fetchAlbumQueue(album, ref);
    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    await ref.read(videoPlayerProvider.notifier).addToTemporaryQueue(queue);
    if (context.mounted) {
      FladderSnack.show(context.localized.addedToQueue(queue.length), context: context);
    }
  }
}

extension ArtistModelInstantMixPlayback on ArtistModel? {
  Future<void> playInstantMix(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final artist = this;
    if (artist == null) return;

    await _playInstantMix(
      context,
      ref,
      queueSource: ArtistInstantMixQueueSource(artistId: artist.id, limit: 50),
      startPosition: startPosition,
      showPlaybackOption: showPlaybackOption,
    );
  }
}

extension AudioModelInstantMixPlayback on AudioModel? {
  Future<void> playInstantMix(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    final audio = this;
    if (audio == null) return;

    await _playInstantMix(
      context,
      ref,
      queueSource: AudioInstantMixQueueSource(audioId: audio.id, limit: 50),
      startPosition: startPosition,
      showPlaybackOption: showPlaybackOption,
    );
  }
}

extension AudioModelAddToQueue on AudioModel? {
  Future<void> addToQueue(BuildContext context, WidgetRef ref) async {
    final audio = this;
    if (audio == null) return;

    await ref.read(videoPlayerProvider.notifier).addToTemporaryQueue([audio]);
    if (context.mounted) {
      FladderSnack.show(context.localized.addedToQueue(1), context: context);
    }
  }
}

extension ArtistModelAddToQueue on ArtistModel? {
  Future<void> addToQueue(BuildContext context, WidgetRef ref) async {
    final artist = this;
    if (artist == null) return;

    final queueSource = ArtistCatalogQueueSource(artistId: artist.id, limit: 300);
    final queue = await queueSource.fetchQueue(ref.read);

    if (queue.isEmpty) {
      if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      return;
    }

    await ref.read(videoPlayerProvider.notifier).addToTemporaryQueue(queue);
    if (context.mounted) {
      FladderSnack.show(context.localized.addedToQueue(queue.length), context: context);
    }
  }
}

Future<List<ItemBaseModel>> _fetchAlbumQueue(AlbumModel album, WidgetRef ref) async {
  final response = await ref.read(jellyApiProvider).itemsGet(
        parentId: album.id,
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        enableImages: true,
        imageTypeLimit: 1,
        fields: [ItemFields.primaryimageaspectratio, ItemFields.mediasources, ItemFields.mediastreams],
        sortBy: [ItemSortBy.sortname, ItemSortBy.parentindexnumber],
        sortOrder: [SortOrder.ascending],
        limit: 200,
      );

  final tracks = response.body?.items.whereType<AudioModel>().toList() ?? [];
  return tracks;
}

Future<List<ItemBaseModel>> _fetchAudioTrackQueue(AudioModel audio, WidgetRef ref) async {
  final albumId = audio.albumId ?? audio.parentId;
  if (albumId == null || albumId.isEmpty) {
    return [audio];
  }

  final response = await ref.read(jellyApiProvider).itemsGet(
        parentId: albumId,
        includeItemTypes: [BaseItemKind.audio],
        enableUserData: true,
        enableImages: true,
        imageTypeLimit: 1,
        fields: [ItemFields.primaryimageaspectratio, ItemFields.mediasources, ItemFields.mediastreams],
        sortBy: [ItemSortBy.sortname, ItemSortBy.parentindexnumber],
        sortOrder: [SortOrder.ascending],
        limit: 200,
      );

  final tracks = response.body?.items.whereType<AudioModel>().toList() ?? [];

  if (tracks.isEmpty) {
    return [audio];
  }
  return tracks;
}

Future<void> _playInstantMix(
  BuildContext context,
  WidgetRef ref, {
  required PlaybackQueueSource queueSource,
  Duration? startPosition,
  bool showPlaybackOption = false,
}) async {
  final queue = await queueSource.fetchQueue(ref.read);
  if (queue.isEmpty) {
    if (context.mounted) FladderSnack.show(context.localized.unableToPlayMedia, context: context);
    return;
  }

  final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
        context.mounted ? context : null,
        queue.first,
        libraryQueue: queue,
        queueSource: queueSource,
        showPlaybackOptions: showPlaybackOption,
        startPosition: startPosition,
      ));

  final model = await op.valueOrCancellation(null);
  if (op.isCanceled || model == null) {
    if (!op.isCanceled && !showPlaybackOption && context.mounted) {
      FladderSnack.show(context.localized.unableToPlayMedia, context: context);
    }
    return;
  }

  final currentIndex = queue.indexWhere((element) => element.id == model.item.id).clamp(0, queue.length - 1);
  final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;

  await ref.read(videoPlayerProvider.notifier).loadAudioPlaybackItem(
        model,
        queue,
        currentIndex,
        actualStartPosition,
      );
}

extension ItemBaseModelExtensions on ItemBaseModel? {
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async =>
      switch (this) {
        PhotoAlbumModel album => album.play(context, ref),
        AlbumModel album => album.play(
            context,
            ref,
            startPosition: startPosition,
            showPlaybackOption: showPlaybackOption,
          ),
        AudioModel audio => audio.play(
            context,
            ref,
            startPosition: startPosition,
            showPlaybackOption: showPlaybackOption,
          ),
        ArtistModel artist => artist.playLatestTracks(
            context,
            ref,
            startPosition: startPosition,
            showPlaybackOption: showPlaybackOption,
          ),
        PlaylistModel playlist => playlist.play(
            context,
            ref,
            startPosition: startPosition,
            showPlaybackOption: showPlaybackOption,
          ),
        BookModel book => book.play(context, ref),
        ChannelModel channel => channel.play(context, ref),
        _ => _default(context, this, ref, startPosition: startPosition, showPlaybackOption: showPlaybackOption),
      };

  Future<void> _default(
    BuildContext context,
    ItemBaseModel? itemModel,
    WidgetRef ref, {
    Duration? startPosition,
    bool showPlaybackOption = false,
  }) async {
    if (itemModel == null || _isStartingVideoPlayback) return;
    _isStartingVideoPlayback = true;
    _LoadingDialogHandle? loadingHandle;
    try {
      final op = CancelableOperation.fromFuture(ref.read(playbackModelHelper).createPlaybackModel(
            context,
            itemModel,
            showPlaybackOptions: showPlaybackOption,
            startPosition: startPosition,
          ));

      loadingHandle = _showLoadingIndicator(context, itemModel, op);

      final model = await op.valueOrCancellation(null);
      if (loadingHandle.isCanceled || model == null) {
        loadingHandle.dismiss();
        if (!loadingHandle.isCanceled && !showPlaybackOption && context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      final actualStartPosition = startPosition ?? await model.startDuration() ?? Duration.zero;
      if (loadingHandle.isCanceled) {
        loadingHandle.dismiss();
        return;
      }

      await _playVideo(
        context,
        startPosition: actualStartPosition,
        current: model,
        ref: ref,
        loadingHandle: loadingHandle,
        onBeforeOpenPlayer: () => _isStartingVideoPlayback = false,
      );
    } catch (_) {
      loadingHandle?.dismiss();
      if (!(loadingHandle?.isCanceled ?? false) && !showPlaybackOption && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
    } finally {
      loadingHandle?.dismiss();
      _isStartingVideoPlayback = false;
    }
  }
}

extension ItemBaseModelsBooleans on List<ItemBaseModel> {
  Future<void> playLibraryItems(BuildContext context, WidgetRef ref, {bool shuffle = false}) async {
    if (isEmpty || _isStartingVideoPlayback) return;
    _isStartingVideoPlayback = true;
    _LoadingDialogHandle? loadingHandle;
    try {
      final op = CancelableOperation.fromFuture(Future(() async {
        List<List<ItemBaseModel>> newList = await Future.wait(map((element) async {
          switch (element.type) {
            case FladderItemType.series:
              return await ref.read(jellyApiProvider).fetchEpisodeFromShow(seriesId: element.id);
            default:
              return [element];
          }
        }));

        var expandedList =
            newList.expand((element) => element).toList().where((element) => element.playAble).toList().uniqueBy(
                  (value) => value.id,
                );

        if (shuffle) {
          expandedList.shuffle();
        }

        PlaybackModel? model = await ref.read(playbackModelHelper).createPlaybackModel(
              context,
              expandedList.firstOrNull,
              libraryQueue: expandedList,
            );

        return (model, expandedList);
      }));

      loadingHandle = _showLoadingIndicator(context, null, op);

      final result = await op.valueOrCancellation(null);
      if (loadingHandle.isCanceled || result == null) {
        loadingHandle.dismiss();
        if (!loadingHandle.isCanceled && context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      final PlaybackModel? model = result.$1;
      final List<ItemBaseModel> expandedList = result.$2;

      if (context.mounted) {
        await _playVideo(
          context,
          ref: ref,
          queue: expandedList,
          current: model,
          loadingHandle: loadingHandle,
          onBeforeOpenPlayer: () => _isStartingVideoPlayback = false,
        );
        if (context.mounted) {
          RefreshState.maybeOf(context)?.refresh();
        }
      } else {
        loadingHandle.dismiss();
      }
    } catch (_) {
      loadingHandle?.dismiss();
      if (!(loadingHandle?.isCanceled ?? false) && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
    } finally {
      loadingHandle?.dismiss();
      _isStartingVideoPlayback = false;
    }
  }

  Future<void> playMusicItems(BuildContext context, WidgetRef ref, {bool shuffle = false}) async {
    if (isEmpty) return;

    final videoPlayerNotifier = ref.read(videoPlayerProvider.notifier);
    final op = CancelableOperation.fromFuture(Future(() async {
      final newList = await Future.wait(map((element) async {
        switch (element) {
          case AudioModel audio:
            return <ItemBaseModel>[audio];
          case AlbumModel album:
            return await _fetchAlbumQueue(album, ref);
          case ArtistModel artist:
            return await ArtistCatalogQueueSource(artistId: artist.id, limit: 300).fetchQueue(ref.read);
          default:
            return const <ItemBaseModel>[];
        }
      }));

      final expandedList =
          newList.expand((element) => element).whereType<AudioModel>().cast<ItemBaseModel>().toList().uniqueBy(
                (value) => value.id,
              );

      if (shuffle) {
        expandedList.shuffle();
      }

      final model = await ref.read(playbackModelHelper).createPlaybackModel(
            context,
            expandedList.firstOrNull,
            libraryQueue: expandedList,
          );

      return (model, expandedList);
    }));

    final loadingHandle = _showLoadingIndicator(context, null, op);

    try {
      final result = await op.valueOrCancellation(null);
      if (loadingHandle.isCanceled || result == null) {
        loadingHandle.dismiss();
        if (!loadingHandle.isCanceled && context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      final PlaybackModel? model = result.$1;
      final List<ItemBaseModel> expandedList = result.$2;

      if (model == null || expandedList.isEmpty) {
        loadingHandle.dismiss();
        if (context.mounted) {
          FladderSnack.show(context.localized.unableToPlayMedia, context: context);
        }
        return;
      }

      final currentIndex =
          expandedList.indexWhere((element) => element.id == model.item.id).clamp(0, expandedList.length - 1);
      final actualStartPosition = await model.startDuration() ?? Duration.zero;
      if (loadingHandle.isCanceled) return;

      loadingHandle.dismiss();

      await videoPlayerNotifier.loadAudioPlaybackItem(
        model,
        expandedList,
        currentIndex,
        actualStartPosition,
      );

      if (context.mounted) {
        RefreshState.maybeOf(context)?.refresh();
      }
    } catch (_) {
      if (!loadingHandle.isCanceled && context.mounted) {
        FladderSnack.show(context.localized.unableToPlayMedia, context: context);
      }
    } finally {
      loadingHandle.dismiss();
    }
  }
}

bool _isStartingVideoPlayback = false;

class _LoadingDialogHandle {
  final NavigatorState _rootNav;
  final DialogRoute<void> _route;
  final CancelableOperation _op;
  bool _canceled = false;

  _LoadingDialogHandle._(this._rootNav, this._route, this._op);

  bool get isCanceled => _canceled || _op.isCanceled;

  void cancel() {
    if (_canceled) return;
    _canceled = true;
    try {
      _op.cancel();
    } catch (_) {}
    dismiss();
  }

  void dismiss() {
    if (_route.isActive) {
      _rootNav.removeRoute(_route);
    }
  }
}

_LoadingDialogHandle _showLoadingIndicator(BuildContext context, ItemBaseModel? item, CancelableOperation op) {
  final rootNav = Navigator.of(context, rootNavigator: true);
  late final _LoadingDialogHandle handle;
  final route = DialogRoute<void>(
    context: rootNav.context,
    barrierDismissible: false,
    builder: (dialogContext) => _LoadIndicatorCancelable(
      item: item,
      onCancel: () => handle.cancel(),
    ),
  );
  handle = _LoadingDialogHandle._(rootNav, route, op);
  rootNav.push(route);
  return handle;
}

class _LoadIndicatorCancelable extends StatelessWidget {
  final ItemBaseModel? item;
  final VoidCallback onCancel;
  const _LoadIndicatorCancelable({required this.onCancel, this.item});

  @override
  Widget build(BuildContext context) {
    final radius = const BorderRadius.all(Radius.circular(4));

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          onCancel();
        }
      },
      child: Dialog(
      constraints: const BoxConstraints(
        maxWidth: 450,
        maxHeight: 500,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: 16,
          children: [
            Expanded(
              child: Row(
                spacing: 16,
                children: [
                  if (item != null)
                    Flexible(
                      child: Container(
                        decoration: FladderTheme.defaultPosterDecoration,
                        clipBehavior: Clip.hardEdge,
                        height: 175,
                        child: AspectRatio(
                          aspectRatio: 0.7,
                          child: SquareProgressIndicator(
                            color: Theme.of(context).colorScheme.primary,
                            strokeCap: StrokeCap.round,
                            strokeWidth: 8,
                            child: Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: radius,
                                  color: Theme.of(context).colorScheme.surfaceContainer,
                                ),
                                foregroundDecoration: BoxDecoration(
                                  borderRadius: radius,
                                  border: Border.all(width: 1, color: Colors.white.withAlpha(45)),
                                ),
                                clipBehavior: Clip.hardEdge,
                                child: FladderImage(
                                  image: item!.getPosters?.primary,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SquareProgressIndicator(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Text(
                          context.localized.loading,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        if (item != null) ...[
                          Text(
                            item!.title,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (AdaptiveLayout.inputDeviceOf(context) != InputDevice.dPad)
              IconButton(
                tooltip: context.localized.close,
                onPressed: onCancel,
                icon: const Icon(IconsaxPlusLinear.close_square),
              ),
          ],
        ),
      ),
      ),
    );
  }
}

Future<void> _playVideo(
  BuildContext context, {
  required PlaybackModel? current,
  Duration? startPosition,
  List<ItemBaseModel>? queue,
  required WidgetRef ref,
  VoidCallback? onPlayerExit,
  VoidCallback? onBeforeOpenPlayer,
  _LoadingDialogHandle? loadingHandle,
}) async {
  final isDesktop = AdaptiveLayout.maybeOf(context)?.data.isDesktop ?? false;
  final videoPlayer = ref.read(videoPlayerProvider);
  final videoPlayerNotifier = ref.read(videoPlayerProvider.notifier);

  if (current == null) {
    loadingHandle?.dismiss();
    if (context.mounted) {
      FladderSnack.show(context.localized.unableToPlayMedia, context: context);
    }
    return;
  }

  if (loadingHandle?.isCanceled ?? false) {
    loadingHandle?.dismiss();
    return;
  }

  final Duration actualStartPosition;
  final bool loadedCorrectly;
  try {
    actualStartPosition = startPosition ?? await current.startDuration() ?? Duration.zero;
    if (loadingHandle?.isCanceled ?? false) {
      loadingHandle?.dismiss();
      return;
    }

    loadedCorrectly = await videoPlayerNotifier.loadPlaybackItem(
      current,
      actualStartPosition,
    );
  } catch (_) {
    loadingHandle?.dismiss();
    if (!(loadingHandle?.isCanceled ?? false) && context.mounted) {
      FladderSnack.show(context.localized.errorOpeningMedia, context: context);
    }
    return;
  }

  if (loadingHandle?.isCanceled ?? false) {
    loadingHandle?.dismiss();
    if (loadedCorrectly) {
      unawaited(videoPlayer.stop().catchError((_) {}));
    }
    return;
  }

  if (!loadedCorrectly) {
    loadingHandle?.dismiss();
    if (context.mounted) {
      FladderSnack.show(context.localized.errorOpeningMedia, context: context);
    }
    return;
  }

  loadingHandle?.dismiss();

  if (!context.mounted) {
    unawaited(videoPlayer.stop().catchError((_) {}));
    return;
  }

  onBeforeOpenPlayer?.call();
  await videoPlayerNotifier.openPlayer(context);
  await videoPlayer.waitForPendingStop();
  if (context.mounted && isDesktop && defaultTargetPlatform != TargetPlatform.macOS) {
    fullScreenHelper.closeFullScreen(ref);
  }

  if (context.mounted) {
    if (loadingHandle?.isCanceled ?? false) return;
    await context.refreshData();
  }

  onPlayerExit?.call();
}
