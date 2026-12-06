import 'dart:js_interop';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as html;

import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/widgets/full_screen_helpers/full_screen_wrapper.dart';

class FullScreenHelper implements FullScreenWrapper {
  const FullScreenHelper._();
  factory FullScreenHelper.instantiate() => const FullScreenHelper._();
  @override
  Future<void> closeFullScreen(WidgetRef ref) async {
    if (html.document.fullscreenElement != null) {
      try {
        await html.document.exitFullscreen().toDart;
      } catch (_) {}
      if (!ref.context.mounted) return;
      ref.read(mediaPlaybackProvider.notifier).update((state) => state.copyWith(fullScreen: false));
    }
  }

  @override
  Future<void> toggleFullScreen(WidgetRef ref) async {
    final isFullScreen = html.document.fullscreenElement != null;

    try {
      if (isFullScreen) {
        await html.document.exitFullscreen().toDart;
      } else {
        await html.document.documentElement?.requestFullscreen().toDart;
      }
    } catch (_) {}
    if (!ref.context.mounted) return;
    ref
        .read(mediaPlaybackProvider.notifier)
        .update((state) => state.copyWith(fullScreen: html.document.fullscreenElement != null));
  }
}
