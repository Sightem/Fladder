import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:archive/archive_io.dart';
import 'package:chopper/chopper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/book_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/service_provider.dart';
import 'package:fladder/providers/user_provider.dart';

/// Resolves [entryName] safely inside [baseDir], returning `null` if the entry
/// attempts path traversal (Zip Slip), is absolute, contains null bytes, or
/// escapes [baseDir].
String? resolveSafeArchiveEntryPath(String baseDir, String entryName) {
  if (entryName.isEmpty || entryName.contains('\x00')) return null;
  final normalizedEntry = entryName.replaceAll('\\', '/');
  if (p.isAbsolute(normalizedEntry) || normalizedEntry.startsWith('/')) {
    return null;
  }
  if (RegExp(r'^[a-zA-Z]:').hasMatch(normalizedEntry)) {
    return null;
  }
  final canonicalBase = p.canonicalize(baseDir);
  final candidate = p.canonicalize(p.join(canonicalBase, normalizedEntry));
  if (!p.isWithin(canonicalBase, candidate)) {
    return null;
  }
  return candidate;
}

/// Sanitizes an item ID for safe use as a single directory name component.
String sanitizeBookDirectoryName(String? rawId) {
  final sanitized = (rawId ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  if (sanitized.isEmpty || sanitized == '.' || sanitized == '..') {
    return 'book';
  }
  return sanitized;
}

class BookViewerModel {
  final BookModel? book;
  final bool loading;
  final List<String> pages;
  final int currentPage;
  BookViewerModel({
    this.book,
    this.loading = false,
    this.pages = const [],
    this.currentPage = 0,
  });

  int get clampedCurrentPage => currentPage.clamp(0, pages.length);

  BookViewerModel copyWith({
    ValueGetter<BookModel?>? book,
    bool? loading,
    List<String>? pages,
    int? currentPage,
  }) {
    return BookViewerModel(
      book: book != null ? book.call() : this.book,
      loading: loading ?? this.loading,
      pages: pages ?? this.pages,
      currentPage: currentPage ?? this.currentPage,
    );
  }
}

final bookViewerProvider = StateNotifierProvider<BookViewerNotifier, BookViewerModel>((ref) {
  ref.watch(userProvider.select((u) => (u?.id, u?.credentials.url)));
  return BookViewerNotifier(ref);
});

class BookViewerNotifier extends StateNotifier<BookViewerModel> {
  BookViewerNotifier(this.ref) : super(BookViewerModel());

  final Ref ref;

  Directory? _savedDirectory;
  int _fetchGeneration = 0;

  late final JellyService api = ref.read(jellyApiProvider);

  Future<List<String>?> fetchBook(BookModel? book) async {
    final generation = ++_fetchGeneration;
    final oldState = state.copyWith();
    final oldDirectory = _savedDirectory;
    _savedDirectory = null;
    state = state.copyWith(loading: true, book: () => book, pages: const [], currentPage: 0);

    try {
      // Stop and cleanup old state
      await _stopPlaybackOldState(oldState, oldDirectory);
      if (!mounted || generation != _fetchGeneration) return null;

      if (book == null) {
        return null;
      }

      final response = await api.itemsItemIdDownloadGet(itemId: book.id);
      if (!mounted || generation != _fetchGeneration) return null;
      if (!response.isSuccessful || response.bodyBytes.isEmpty) {
        return null;
      }

      final bookDirectory = sanitizeBookDirectoryName(book.id);
      final tempDir = (await getTemporaryDirectory()).path;
      final directory = Directory(p.join(tempDir, bookDirectory));
      await directory.create(recursive: true);
      _savedDirectory = directory;

      final pagesBaseDir = p.join(directory.path, 'Pages');
      await Directory(pagesBaseDir).create(recursive: true);

      final bookFile = File(p.join(directory.path, 'archive.book'));
      await bookFile.writeAsBytes(response.bodyBytes);

      final List<String> imagesPath = [];
      InputFileStream? inputStream;
      try {
        inputStream = InputFileStream(bookFile.path);
        final archive = ZipDecoder().decodeStream(inputStream);

        for (final file in archive.files) {
          if (!file.isFile || !_isImageFile(file.name)) continue;
          final safePath = resolveSafeArchiveEntryPath(pagesBaseDir, file.name);
          if (safePath == null) {
            log('Skipping unsafe archive entry (path traversal rejected): ${file.name}');
            continue;
          }
          await File(safePath).parent.create(recursive: true);
          final outputStream = OutputFileStream(safePath);
          try {
            file.writeContent(outputStream);
          } finally {
            await outputStream.close();
          }
          imagesPath.add(safePath);
        }
      } finally {
        await inputStream?.close();
        if (bookFile.existsSync()) {
          await bookFile.delete();
        }
      }

      if (!mounted || generation != _fetchGeneration) return null;
      state = state.copyWith(pages: imagesPath, loading: false);
      return imagesPath;
    } catch (e) {
      log(e.toString());
      return null;
    } finally {
      if (mounted && generation == _fetchGeneration && state.loading) {
        state = state.copyWith(loading: false);
      }
    }
  }

  //Simple file checker
  bool _isImageFile(String filePath) {
    final imageExtensions = ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'tiff', 'tif', 'webp'];
    final fileExtension = filePath.toLowerCase().split('.').last;
    return imageExtensions.contains(fileExtension);
  }

  Future<Response?> updatePlayback(int page) async {
    if (state.book == null) return null;
    if (page == state.currentPage) return null;
    state = state.copyWith(currentPage: page);
    return await api.sessionsPlayingStoppedPost(
      body: PlaybackStopInfo(
        itemId: state.book?.id,
        mediaSourceId: state.book?.id,
        positionTicks: state.clampedCurrentPage * 10000,
      ),
    );
  }

  Future<Response?> _stopPlaybackOldState(BookViewerModel oldState, Directory? oldDirectory) async {
    if (oldState.book == null) return null;

    try {
      if (oldState.clampedCurrentPage < oldState.pages.length && oldState.pages.isNotEmpty) {
        await ref.read(userProvider.notifier).markAsPlayed(false, oldState.book?.id ?? "");
      }

      final response = await api.sessionsPlayingStoppedPost(
          body: PlaybackStopInfo(
        itemId: oldState.book?.id,
        mediaSourceId: oldState.book?.id,
        positionTicks: oldState.clampedCurrentPage * 10000,
      ));

      if (oldState.clampedCurrentPage >= oldState.pages.length && oldState.pages.isNotEmpty) {
        await ref.read(userProvider.notifier).markAsPlayed(true, oldState.book?.id ?? "");
      }

      return response;
    } finally {
      await _cleanUp(oldState.pages, oldDirectory);
    }
  }

  Future<Response?> stopPlayback() async {
    final current = state;
    if (current.book == null) return null;
    final directory = _savedDirectory;
    state = BookViewerModel();
    _savedDirectory = null;

    try {
      if (current.clampedCurrentPage < current.pages.length && current.pages.isNotEmpty) {
        await ref.read(userProvider.notifier).markAsPlayed(false, current.book?.id ?? "");
      }

      final response = await api.sessionsPlayingStoppedPost(
          body: PlaybackStopInfo(
        itemId: current.book?.id,
        mediaSourceId: current.book?.id,
        positionTicks: current.clampedCurrentPage * 10000,
      ));

      if (current.clampedCurrentPage >= current.pages.length && current.pages.isNotEmpty) {
        await ref.read(userProvider.notifier).markAsPlayed(true, current.book?.id ?? "");
      }

      return response;
    } finally {
      await _cleanUp(current.pages, directory);
    }
  }

  Future<void> _cleanUp(List<String> pages, Directory? directory) async {
    try {
      for (var i = 0; i < pages.length; i++) {
        final file = File(pages[i]);
        if (file.existsSync()) {
          await file.delete();
        }
      }
      if (directory != null && await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (e) {
      log(e.toString());
    }
  }

  @override
  void dispose() {
    _fetchGeneration++;
    final pages = state.pages;
    final directory = _savedDirectory;
    _savedDirectory = null;
    if (pages.isNotEmpty || directory != null) {
      unawaited(_cleanUp(pages, directory));
    }
    super.dispose();
  }

  void setPage(double value) => state = state.copyWith(currentPage: value.toInt());

  void setBook(BookModel book) => state = state.copyWith(
        book: () => book,
      );
}
