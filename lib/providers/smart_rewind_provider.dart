import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

class SmartRewindState {
  final bool tempSubtitlesActive;
  final String? itemId;
  final Duration? restoreAt;

  const SmartRewindState({
    this.tempSubtitlesActive = false,
    this.itemId,
    this.restoreAt,
  });

  const SmartRewindState.idle()
      : tempSubtitlesActive = false,
        itemId = null,
        restoreAt = null;
}

final smartRewindProvider = StateNotifierProvider<SmartRewindNotifier, SmartRewindState>((ref) {
  return SmartRewindNotifier(ref);
});

class SmartRewindNotifier extends StateNotifier<SmartRewindState> {
  SmartRewindNotifier(this.ref) : super(const SmartRewindState.idle());

  final Ref ref;
  bool _restoring = false;

  static const Duration rewindAmount = Duration(seconds: 10);
  static const Duration restoreBuffer = Duration(seconds: 5);

  static SubStreamModel? pickBestSubtitle(
    List<SubStreamModel> tracks, {
    String? preferredLanguage,
  }) {
    final available = tracks.where((s) => s.index != SubStreamModel.no().index).toList();
    if (available.isEmpty) return null;

    if (preferredLanguage != null && preferredLanguage.isNotEmpty) {
      final pref = preferredLanguage.toLowerCase();
      final exact = available.where((s) {
        final lang = s.language.toLowerCase();
        return lang == pref || lang.startsWith(pref) || pref.startsWith(lang);
      }).toList();
      if (exact.isNotEmpty) {
        final nonForced = exact.where((s) => !s.displayTitle.toLowerCase().contains('forced')).toList();
        return nonForced.isNotEmpty ? nonForced.first : exact.first;
      }
    }

    final english = available.where((s) {
      final lang = s.language.toLowerCase();
      return lang == 'eng' || lang == 'en' || lang == 'english';
    }).toList();
    if (english.isNotEmpty) {
      return english.first;
    }

    return available.first;
  }

  Future<void> trigger() async {
    final model = ref.read(playBackModel);
    if (model == null) return;
    final player = ref.read(videoPlayerProvider);
    final playback = ref.read(mediaPlaybackProvider);
    final currentPosition = playback.position;

    final rawTarget = currentPosition - rewindAmount;
    final targetPosition = rawTarget < Duration.zero ? Duration.zero : rawTarget;
    final restoreAt = currentPosition + restoreBuffer;

    final currentSubIndex = model.mediaStreams?.defaultSubStreamIndex ?? -1;
    final subtitlesAreOff = currentSubIndex == -1 || currentSubIndex == SubStreamModel.no().index;

    if (subtitlesAreOff && !state.tempSubtitlesActive) {
      final preferredLang = ref.read(userProvider)?.userConfiguration?.subtitleLanguagePreference;
      final candidate = pickBestSubtitle(
        model.subStreams ?? const [],
        preferredLanguage: preferredLang,
      );
      if (candidate != null) {
        try {
          final newModel = await model.setSubtitle(candidate, player);
          if (newModel != null) {
            ref.read(playBackModel.notifier).update((_) => newModel);
            await ref.read(playbackModelHelper).shouldReload(newModel);
            state = SmartRewindState(
              tempSubtitlesActive: true,
              itemId: model.item.id,
              restoreAt: restoreAt,
            );
          }
        } catch (_) {
          // Proceed with the rewind seek even if subtitle toggling fails.
        }
      }
    } else if (state.tempSubtitlesActive && state.itemId == model.item.id) {
      final existingRestore = state.restoreAt;
      if (existingRestore == null || restoreAt > existingRestore) {
        state = SmartRewindState(
          tempSubtitlesActive: true,
          itemId: model.item.id,
          restoreAt: restoreAt,
        );
      }
    }

    await player.seek(targetPosition);
  }

  void onPositionChanged(Duration position, String? itemId) {
    if (!state.tempSubtitlesActive || _restoring) return;
    if (itemId == null || itemId != state.itemId) {
      clear();
      return;
    }
    final restoreAt = state.restoreAt;
    if (restoreAt != null && position >= restoreAt) {
      unawaited(_restoreSubtitlesOff());
    }
  }

  void clear() {
    if (state.tempSubtitlesActive) {
      state = const SmartRewindState.idle();
    }
  }

  /// Immediately restores subtitles back to off and clears the temporary subtitle pill.
  Future<void> restoreNow() => _restoreSubtitlesOff();

  Future<void> _restoreSubtitlesOff() async {
    if (_restoring || !state.tempSubtitlesActive) return;
    _restoring = true;
    try {
      final expectedItemId = state.itemId;
      state = const SmartRewindState.idle();
      final model = ref.read(playBackModel);
      if (model == null || model.item.id != expectedItemId) return;
      final player = ref.read(videoPlayerProvider);
      final newModel = await model.setSubtitle(SubStreamModel.no(), player);
      if (newModel != null) {
        ref.read(playBackModel.notifier).update((_) => newModel);
        await ref.read(playbackModelHelper).shouldReload(newModel);
      }
    } catch (_) {
      // Ignore subtitle restore failures during teardown/network loss.
    } finally {
      _restoring = false;
    }
  }
}
