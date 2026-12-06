import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:async/async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fladder/util/screen_brightness_helper.dart';
import 'package:volume_controller/volume_controller.dart';

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/chapters_model.dart';
import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/items/media_segments_model.dart';
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/media_playback_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/pip_provider.dart';
import 'package:fladder/providers/settings/client_settings_provider.dart';
import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/sleep_timer_provider.dart';
import 'package:fladder/providers/smart_rewind_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/shared/default_title_bar.dart';
import 'package:fladder/screens/shared/media/components/item_logo.dart';
import 'package:fladder/screens/video_player/components/video_playback_information.dart';
import 'package:fladder/screens/video_player/components/video_player_brightness_indicator.dart';
import 'package:fladder/screens/video_player/components/video_player_chapters.dart';
import 'package:fladder/screens/video_player/components/video_player_controls_extras.dart';
import 'package:fladder/screens/video_player/components/video_player_options_sheet.dart';
import 'package:fladder/screens/video_player/components/video_player_quality_controls.dart';
import 'package:fladder/screens/video_player/components/video_player_queue.dart';
import 'package:fladder/screens/video_player/components/video_player_screenshot_indicator.dart';
import 'package:fladder/screens/video_player/components/video_player_seek_indicator.dart';
import 'package:fladder/screens/video_player/components/video_player_sleep_timer_dialog.dart';
import 'package:fladder/screens/video_player/components/video_player_speed_indicator.dart';
import 'package:fladder/screens/video_player/components/video_player_stats_hud.dart';
import 'package:fladder/screens/video_player/components/video_player_subtitle_offset_indicator.dart';
import 'package:fladder/screens/video_player/components/video_player_volume_indicator.dart';
import 'package:fladder/screens/video_player/components/video_progress_bar.dart';
import 'package:fladder/screens/video_player/components/video_volume_slider.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/duration_extensions.dart';
import 'package:fladder/util/input_handler.dart';
import 'package:fladder/util/list_padding.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/string_extensions.dart';
import 'package:fladder/widgets/full_screen_helpers/full_screen_wrapper.dart';
import 'package:fladder/wrappers/pip_manager.dart';

class DesktopControls extends ConsumerStatefulWidget {
  final bool nextUpVisible;

  const DesktopControls({this.nextUpVisible = false, super.key});

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _DesktopControlsState();
}

class _DesktopControlsState extends ConsumerState<DesktopControls> {
  final GlobalKey _bottomControlsKey = GlobalKey();

  late final initInputDevice = AdaptiveLayout.inputDeviceOf(context);

  late RestartableTimer timer = RestartableTimer(
    const Duration(seconds: 5),
    () => mounted ? toggleOverlay(value: false) : null,
  );

  late final RestartableTimer _unlockHintTimer = RestartableTimer(
    const Duration(seconds: 3),
    () {
      if (mounted) setState(() => _showUnlockHint = false);
    },
  );
  bool _showUnlockHint = false;

  double? previousVolume;

  final fadeDuration = const Duration(milliseconds: 350);
  bool showOverlay = true;
  SystemUiMode? _currentSystemUiMode;

  bool _speedBoostActive = false;
  double? _originalSpeed;
  bool _isClosing = false;

  Offset? _doubleTapPosition;

  final SeekIndicatorController _seekController = SeekIndicatorController();

  late final double topPadding = MediaQuery.of(context).viewPadding.top;
  late final double bottomPadding = MediaQuery.of(context).viewPadding.bottom;

  EdgeInsets _stablePadding = EdgeInsets.zero;
  Orientation? _stablePaddingOrientation;

  String? _vDragSide;
  double? _vDragStartValue;
  double? _vDragLastValue;
  double _vDragPendingDelta = 0.0;
  bool _vDragEnded = false;
  int _vDragGeneration = 0;

  int? _lastSelectedSubtitleIndex;
  String? _lastAutoSkippedSegmentId;

  @override
  void initState() {
    super.initState();
    timer.reset();
    _unlockHintTimer.cancel();
    _lastSelectedSubtitleIndex = null;
  }

  @override
  void dispose() {
    timer.cancel();
    _unlockHintTimer.cancel();
    if (_speedBoostActive && _originalSpeed != null) {
      _speedBoostActive = false;
      final restoredSpeed = _originalSpeed!;
      _originalSpeed = null;
      try {
        ref.read(videoPlayerProvider).setSpeed(restoredSpeed);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isInPip = ref.watch(pipStateProvider).asData?.value ?? false;
    final player = ref.watch(videoPlayerProvider);
    if (isInPip && defaultTargetPlatform == TargetPlatform.android) {
      // Android captures the Flutter surface. iOS displays video in a separate system window.
      final pipSubtitleWidget = player.subtitleWidget(false, controlsKey: _bottomControlsKey);
      return Stack(
        children: [
          if (pipSubtitleWidget != null) Positioned.fill(child: pipSubtitleWidget),
        ],
      );
    }
    final mediaSegments = ref.watch(playBackModel.select((value) => value?.mediaSegments));
    final subtitleWidget = player.subtitleWidget(showOverlay && !widget.nextUpVisible, controlsKey: _bottomControlsKey);
    final isDesktop = AdaptiveLayout.of(context).isDesktop || kIsWeb;
    final speedBoostEnabled = ref.watch(videoPlayerSettingsProvider.select((value) => value.enableSpeedBoost));
    final isLocked = ref.watch(videoPlayerLockedProvider);

    ref.listen<bool>(videoPlayerLockedProvider, (previous, next) {
      if (previous == next) return;
      if (next) {
        _deactivateSpeedBoost();
        toggleOverlay(value: false);
        setState(() => _showUnlockHint = true);
        _unlockHintTimer.reset();
      } else {
        _unlockHintTimer.cancel();
        setState(() => _showUnlockHint = false);
        toggleOverlay(value: true);
      }
    });
    ref.listen<Duration>(
      mediaPlaybackProvider.select((value) => value.position),
      (previous, next) {
        final currentModel = ref.read(playBackModel);
        ref.read(smartRewindProvider.notifier).onPositionChanged(next, currentModel?.item.id);
        _checkAutoSkipSegment(next, currentModel?.mediaSegments);
      },
    );

    return MediaQuery(
      data: _stableMediaQuery(context),
      child: Listener(
        onPointerSignal: isLocked ? null : setVolume,
        child: InputHandler(
          autoFocus: true,
          keyMap: ref.watch(videoPlayerSettingsProvider.select((value) => value.currentShortcuts)),
          keyMapResult: isLocked ? (_) => false : _onKey,
          onKeyEvent: !isLocked && isDesktop && speedBoostEnabled
              ? (node, event) {
                  if (event.logicalKey == LogicalKeyboardKey.space) {
                    return _handleSpacebarEvent(event);
                  }
                  return KeyEventResult.ignored;
                }
              : null,
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) {
                if (ref.read(videoPlayerLockedProvider)) {
                  setState(() => _showUnlockHint = true);
                  _unlockHintTimer.reset();
                  return;
                }
                closePlayer();
              }
            },
            child: MouseRegion(
              cursor: showOverlay || (isLocked && _showUnlockHint) ? SystemMouseCursors.basic : SystemMouseCursors.none,
              onExit: isLocked ? null : (event) => toggleOverlay(value: false),
              onEnter: isLocked ? null : (event) => toggleOverlay(value: true),
              onHover: !isLocked && (AdaptiveLayout.of(context).isDesktop || kIsWeb)
                  ? (event) => toggleOverlay(value: true)
                  : null,
              child: Stack(
                children: [
                  if (isLocked) ...[
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          setState(() => _showUnlockHint = !_showUnlockHint);
                          if (_showUnlockHint) {
                            _unlockHintTimer.reset();
                          } else {
                            _unlockHintTimer.cancel();
                          }
                        },
                      ),
                    ),
                    SafeArea(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 32),
                          child: IgnorePointer(
                            ignoring: !_showUnlockHint,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 200),
                              opacity: _showUnlockHint ? 1 : 0,
                              child: FilledButton.tonalIcon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.black.withValues(alpha: 0.72),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                ),
                                onPressed: () => ref.read(videoPlayerLockedProvider.notifier).state = false,
                                icon: const Icon(IconsaxPlusBold.lock_1, size: 20),
                                label: const Text("Tap to unlock"),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: widget.nextUpVisible,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 250),
                        opacity: widget.nextUpVisible ? 0 : 1,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: SafeArea(
                                top: true,
                                bottom: false,
                                left: false,
                                right: false,
                                child: Consumer(
                                  builder: (context, ref, _) {
                                    final enableEdgeGestures = initInputDevice == InputDevice.touch &&
                                        ref.watch(videoPlayerSettingsProvider.select((v) => v.enableEdgeGestures));
                                    return GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: initInputDevice == InputDevice.pointer ? null : () => toggleOverlay(),
                                      onDoubleTapDown:
                                          initInputDevice == InputDevice.touch ? _handleDoubleTapDown : null,
                                      onDoubleTap: initInputDevice == InputDevice.pointer
                                          ? () => fullScreenHelper.toggleFullScreen(ref)
                                          : _handleDoubleTapSeek,
                                      onLongPressStart:
                                          initInputDevice == InputDevice.touch ? _handleLongPressStart : null,
                                      onLongPressEnd:
                                          initInputDevice == InputDevice.touch ? _handleLongPressEnd : null,
                                      onVerticalDragStart: enableEdgeGestures ? _handleVerticalDragStart : null,
                                      onVerticalDragUpdate: enableEdgeGestures ? _handleVerticalDragUpdate : null,
                                      onVerticalDragEnd: enableEdgeGestures ? _handleVerticalDragEnd : null,
                                      onVerticalDragCancel: enableEdgeGestures ? _handleVerticalDragCancel : null,
                                      //better play/pause handling on Desktop (works with dragging on click)
                                      onHorizontalDragDown: initInputDevice == InputDevice.pointer
                                          ? (details) => player.playOrPause()
                                          : null,
                                    );
                                  },
                                ),
                              ),
                            ),
                            if (AdaptiveLayout.of(context).isDesktop)
                              Consumer(builder: (context, ref, child) {
                                final playing = ref.watch(mediaPlaybackProvider.select((value) => value.playing));
                                final buffering = ref.watch(mediaPlaybackProvider.select((value) => value.buffering));
                                return playButton(playing, buffering);
                              }),
                            IgnorePointer(
                              ignoring: !showOverlay,
                              child: GestureDetector(
                                onTap: initInputDevice == InputDevice.pointer ? null : () => toggleOverlay(),
                                child: Column(
                                  children: [
                                    AnimatedOpacity(
                                      duration: fadeDuration,
                                      opacity: showOverlay ? 1 : 0,
                                      child: RepaintBoundary(
                                        child: (initInputDevice == InputDevice.touch &&
                                                !AdaptiveLayout.of(context).isDesktop)
                                            ? _mobileTopBar(context)
                                            : topButtons(context),
                                      ),
                                    ),
                                    if (initInputDevice == InputDevice.touch && !AdaptiveLayout.of(context).isDesktop)
                                      Expanded(
                                        child: AnimatedOpacity(
                                          duration: fadeDuration,
                                          opacity: showOverlay ? 1 : 0,
                                          child: RepaintBoundary(child: _mobileCenterTransport(context)),
                                        ),
                                      )
                                    else
                                      const Spacer(),
                                    AnimatedOpacity(
                                      duration: fadeDuration,
                                      opacity: showOverlay ? 1 : 0,
                                      child: RepaintBoundary(
                                        child: (initInputDevice == InputDevice.touch &&
                                                !AdaptiveLayout.of(context).isDesktop)
                                            ? _mobileBottomBar(context)
                                            : bottomButtons(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            VideoPlayerSeekIndicator(controller: _seekController),
                            const VideoPlayerVolumeIndicator(),
                            const VideoPlayerSubtitleOffsetIndicator(),
                            const VideoPlayerBrightnessIndicator(),
                            const VideoPlayerSpeedIndicator(),
                            const VideoPlayerScreenshotIndicator(),
                            Consumer(
                              builder: (context, ref, child) {
                                final position = ref.watch(mediaPlaybackProvider.select((value) => value.position));
                                MediaSegment? segment = mediaSegments?.atPosition(position);
                                SegmentVisibility forceShow =
                                    segment?.visibility(position, force: showOverlay) ?? SegmentVisibility.hidden;
                                final segmentSkipType = ref.watch(videoPlayerSettingsProvider
                                    .select((value) => value.segmentSkipSettings[segment?.type]));

                                return Stack(
                                  children: [
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: Padding(
                                        padding: const EdgeInsets.all(32),
                                        child: SkipSegmentButton(
                                          segment: segment,
                                          skipType: segmentSkipType,
                                          visibility: forceShow,
                                          pressedSkip: () => skipToSegmentEnd(segment, null),
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Keep the existing subtitle widget visible while Next-up hides the controls.
                  if (subtitleWidget != null) Positioned.fill(child: IgnorePointer(child: subtitleWidget)),
                  const VideoPlayerStatsHud(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  MediaQueryData _stableMediaQuery(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final current = mediaQuery.viewPadding;
    if (_stablePaddingOrientation != mediaQuery.orientation) {
      _stablePaddingOrientation = mediaQuery.orientation;
      _stablePadding = current;
    } else {
      _stablePadding = EdgeInsets.fromLTRB(
        math.max(_stablePadding.left, current.left),
        math.max(_stablePadding.top, current.top),
        math.max(_stablePadding.right, current.right),
        math.max(_stablePadding.bottom, current.bottom),
      );
    }
    return mediaQuery.copyWith(padding: _stablePadding, viewPadding: _stablePadding);
  }

  Widget playButton(bool playing, bool buffering) {
    return Align(
      alignment: Alignment.center,
      child: AnimatedScale(
        curve: Curves.easeInOutCubicEmphasized,
        scale: playing
            ? 0
            : buffering
                ? 0
                : 1,
        duration: const Duration(milliseconds: 250),
        child: IconButton.outlined(
          onPressed: () => ref.read(videoPlayerProvider).play(),
          isSelected: true,
          iconSize: 65,
          tooltip: "Resume video",
          icon: const Icon(IconsaxPlusBold.play),
        ),
      ),
    );
  }

  String _mobilePlayerTitle(ItemBaseModel? item) {
    if (item == null) return '';
    if (item is EpisodeModel) {
      final show = item.seriesName ?? item.name;
      return '$show • S${item.season}:E${item.episode} "${item.name}"';
    }
    return item.name;
  }

  Widget _mobileTopBar(BuildContext context) {
    final currentItem = ref.watch(playBackModel.select((value) => value?.item));
    final title = _mobilePlayerTitle(currentItem);
    final safePadding = MediaQuery.paddingOf(context);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.78),
            Colors.black.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(12.0, safePadding.left + 8),
          math.max(8.0, safePadding.top + 4),
          math.max(12.0, safePadding.right + 8),
          14,
        ),
        child: Row(
          children: [
            Tooltip(
              message: context.localized.stop,
              child: IconButton(
                onPressed: () {
                  AppleHig.lightHaptic();
                  closePlayer();
                },
                icon: const Icon(LucideIcons.chevronLeft, size: 24, color: FladderPalette.textPrimary),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: FladderPalette.textPrimary,
                      letterSpacing: -0.2,
                      shadows: [Shadow(color: Color(0xAA000000), blurRadius: 8)],
                    ),
                  ),
                  Consumer(
                    builder: (context, ref, _) {
                      final tempSubs = ref.watch(smartRewindProvider.select((v) => v.tempSubtitlesActive));
                      final sleepTimer = ref.watch(sleepTimerProvider);
                      if (!tempSubs && !sleepTimer.isActive) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 6,
                          alignment: WrapAlignment.center,
                          children: [
                            if (tempSubs)
                              GestureDetector(
                                onTap: () {
                                  resetTimer();
                                  unawaited(ref.read(smartRewindProvider.notifier).restoreNow());
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.glassButtonFill,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: FladderPalette.borderSubtle),
                                  ),
                                  child: const Text(
                                    'Temp subs • Tap to clear',
                                    style: TextStyle(fontSize: 11, color: FladderPalette.textPrimary),
                                  ),
                                ),
                              ),
                            if (sleepTimer.isActive)
                              GestureDetector(
                                onTap: () {
                                  resetTimer();
                                  showSleepTimerDialog(context);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.glassButtonFill,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: FladderPalette.borderSubtle),
                                  ),
                                  child: Text(
                                    'Sleep ${sleepTimer.shortLabel}',
                                    style: const TextStyle(fontSize: 11, color: FladderPalette.textPrimary),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (pipPlatformSupported)
                  Tooltip(
                    message: context.localized.pictureInPictureTitle,
                    child: IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: FladderPalette.glassButtonFill,
                        side: const BorderSide(color: FladderPalette.borderHairline),
                      ),
                      onPressed: () {
                        AppleHig.lightHaptic();
                        enterPlayerPip(context, ref);
                      },
                      icon: const Icon(LucideIcons.pictureInPicture2, size: 19, color: FladderPalette.textPrimary),
                    ),
                  ),
                if (!kIsWeb) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Rotate screen',
                    child: IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: FladderPalette.glassButtonFill,
                        side: const BorderSide(color: FladderPalette.borderHairline),
                      ),
                      onPressed: () {
                        AppleHig.selectionHaptic();
                        resetTimer();
                        final current = MediaQuery.orientationOf(context);
                        final target = current == Orientation.portrait ? Orientation.landscape : Orientation.portrait;
                        ref.read(playerOrientationOverrideProvider.notifier).state = target;
                        SystemChrome.setPreferredOrientations(
                          target == Orientation.landscape
                              ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
                              : const [DeviceOrientation.portraitUp],
                        );
                      },
                      icon: const Icon(LucideIcons.smartphone, size: 19, color: FladderPalette.textPrimary),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileCenterTransport(BuildContext context) {
    final skipBackSecs = ref.watch(userProvider.select((u) => u?.userSettings?.skipBackDuration.inSeconds)) ?? 10;
    final skipForwardSecs = ref.watch(userProvider.select((u) => u?.userSettings?.skipForwardDuration.inSeconds)) ?? 10;

    return Center(
      child: Consumer(
        builder: (context, ref, _) {
          final playing = ref.watch(mediaPlaybackProvider.select((v) => v.playing));
          final buffering = ref.watch(mediaPlaybackProvider.select((v) => v.buffering));

          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MobileSkipCircleButton(
                icon: LucideIcons.rotateCcw,
                seconds: skipBackSecs,
                tooltip: 'Rewind ${skipBackSecs}s',
                onTap: () {
                  AppleHig.lightHaptic();
                  resetTimer();
                  seekBack(ref, seconds: skipBackSecs);
                },
              ),
              const SizedBox(width: 44),
              SizedBox(
                width: 64,
                height: 64,
                child: buffering
                    ? const Center(child: FladderAdaptiveSpinner(radius: 18, color: FladderPalette.textPrimary))
                    : IconButton(
                        iconSize: 42,
                        tooltip: playing ? 'Pause' : 'Play',
                        onPressed: () {
                          AppleHig.lightHaptic();
                          resetTimer();
                          ref.read(videoPlayerProvider).playOrPause();
                        },
                        icon: Icon(
                          playing ? LucideIcons.pause : LucideIcons.play,
                          size: 42,
                          color: FladderPalette.textPrimary,
                        ),
                      ),
              ),
              const SizedBox(width: 44),
              _MobileSkipCircleButton(
                icon: LucideIcons.rotateCw,
                seconds: skipForwardSecs,
                tooltip: 'Forward ${skipForwardSecs}s',
                onTap: () {
                  AppleHig.lightHaptic();
                  resetTimer();
                  seekForward(ref, seconds: skipForwardSecs);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showCombinedAudioSubtitlesSheet(BuildContext context) async {
    AppleHig.selectionHaptic();
    resetTimer();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: FladderPalette.surface1,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FladderSheetHeader(title: 'Audio & Subtitles'),
            ListTile(
              leading: const Icon(LucideIcons.captions, color: FladderPalette.textPrimary),
              title: Text(context.localized.subtitles),
              trailing: const Icon(LucideIcons.chevronRight, size: 18, color: FladderPalette.textMuted),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showSubSelection(context);
              },
            ),
            ListTile(
              leading: const Icon(LucideIcons.volume2, color: FladderPalette.textPrimary),
              title: Text(context.localized.audio(1)),
              trailing: const Icon(LucideIcons.chevronRight, size: 18, color: FladderPalette.textMuted),
              onTap: () {
                Navigator.of(sheetContext).pop();
                showAudioSelection(context);
              },
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _mobileBottomBar(BuildContext context) {
    final safePadding = MediaQuery.paddingOf(context);
    final playbackRate = ref.watch(playbackRateProvider);
    final speedLabel = playbackRate == playbackRate.roundToDouble()
        ? '${playbackRate.toInt()}x'
        : '${playbackRate}x';

    return Container(
      key: _bottomControlsKey,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: 0.86),
            Colors.black.withValues(alpha: 0.0),
          ],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          math.max(16.0, safePadding.left + 8),
          14,
          math.max(16.0, safePadding.right + 8),
          math.max(12.0, safePadding.bottom + 8),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Consumer(
              builder: (context, ref, _) {
                final mediaPlayback = ref.watch(mediaPlaybackProvider);
                final remaining = mediaPlayback.duration - mediaPlayback.position;
                final safeRemaining = remaining.isNegative ? Duration.zero : remaining;
                return RepaintBoundary(
                  child: Row(
                    children: [
                      Text(
                        mediaPlayback.position.readAbleDuration,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: FladderPalette.textPrimary,
                          fontFeatures: AppleHig.tabularNumbers,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            activeTrackColor: FladderPalette.accent,
                            inactiveTrackColor: const Color(0x40FFFFFF),
                            thumbColor: FladderPalette.textPrimary,
                          ),
                          child: SizedBox(
                            height: 28,
                            child: VideoProgressBar(
                              duration: mediaPlayback.duration,
                              position: mediaPlayback.position,
                              buffer: mediaPlayback.buffer,
                              buffering: mediaPlayback.buffering,
                              timerReset: () => timer.reset(),
                              onPositionChanged: (position) => ref.read(videoPlayerProvider).seek(position),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '-${safeRemaining.readAbleDuration}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: FladderPalette.textSecondary,
                          fontFeatures: AppleHig.tabularNumbers,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final showLabels = constraints.maxWidth >= 620;

                Widget utilityBtn({
                  required IconData icon,
                  required String label,
                  required String tooltip,
                  required VoidCallback onPressed,
                }) {
                  if (!showLabels) {
                    return Tooltip(
                      message: tooltip,
                      child: IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: onPressed,
                        icon: Icon(icon, size: 20, color: FladderPalette.textPrimary),
                      ),
                    );
                  }
                  return Flexible(
                    child: Tooltip(
                      message: tooltip,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: onPressed,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(icon, size: 17, color: FladderPalette.textPrimary),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: FladderPalette.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    utilityBtn(
                      icon: LucideIcons.gauge,
                      label: 'Speed ($speedLabel)',
                      tooltip: 'Playback speed',
                      onPressed: () {
                        AppleHig.selectionHaptic();
                        resetTimer();
                        showPlaybackSpeed(context);
                      },
                    ),
                    utilityBtn(
                      icon: LucideIcons.lock,
                      label: 'Lock',
                      tooltip: 'Lock controls',
                      onPressed: () {
                        AppleHig.lightHaptic();
                        ref.read(videoPlayerLockedProvider.notifier).state = true;
                      },
                    ),
                    utilityBtn(
                      icon: LucideIcons.messageCircleQuestion,
                      label: 'What did they say?',
                      tooltip: 'What did they say? (-10s + temp subs)',
                      onPressed: () {
                        AppleHig.lightHaptic();
                        resetTimer();
                        unawaited(ref.read(smartRewindProvider.notifier).trigger());
                      },
                    ),
                    utilityBtn(
                      icon: LucideIcons.listVideo,
                      label: (ref.watch(playBackModel.select((v) => v?.queue.length ?? 0))) > 1
                          ? 'Episodes'
                          : (ref.watch(playBackModel.select((v) => v?.chapters?.isNotEmpty ?? false)))
                              ? 'Chapters'
                              : 'Queue',
                      tooltip: 'Episodes & Chapters',
                      onPressed: () async {
                        AppleHig.selectionHaptic();
                        resetTimer();
                        final pb = ref.read(playBackModel);
                        if (pb != null && pb.queue.length > 1) {
                          final wasPlayingBeforeQueue = ref.read(mediaPlaybackProvider).playing;
                          var selectedItem = false;
                          if (wasPlayingBeforeQueue) {
                            await ref.read(videoPlayerProvider).pause();
                          }
                          if (!context.mounted) return;
                          await showFullScreenItemQueue(
                            context,
                            items: pb.queue,
                            currentItem: pb.item,
                            playSelected: (selected) async {
                              selectedItem = true;
                              await ref.read(playbackModelHelper).loadNewVideo(selected);
                            },
                          );
                          if (!selectedItem && wasPlayingBeforeQueue && mounted) {
                            await ref.read(videoPlayerProvider).play();
                          }
                        } else if (pb != null && (pb.chapters?.isNotEmpty ?? false)) {
                          showPlayerChapterDialogue(
                            context,
                            chapters: pb.chapters!,
                            currentPosition: ref.read(mediaPlaybackProvider).position,
                            onChapterTapped: (chapter) => ref.read(videoPlayerProvider).seek(chapter.startPosition),
                          );
                        } else {
                          await showVideoPlayerOptions(context, () => minimizePlayer(context));
                        }
                      },
                    ),
                    utilityBtn(
                      icon: LucideIcons.captions,
                      label: 'Audio & Subtitles',
                      tooltip: 'Audio & Subtitles',
                      onPressed: () => _showCombinedAudioSubtitlesSheet(context),
                    ),
                    utilityBtn(
                      icon: LucideIcons.ellipsis,
                      label: 'More',
                      tooltip: context.localized.moreOptions,
                      onPressed: () {
                        AppleHig.selectionHaptic();
                        resetTimer();
                        showVideoPlayerOptions(context, () => minimizePlayer(context));
                      },
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget topButtons(BuildContext context) {
    final currentItem = ref.watch(playBackModel.select((value) => value?.item));
    final maxHeight = 150.clamp(50, (MediaQuery.sizeOf(context).height * 0.25).clamp(51, double.maxFinite)).toDouble();
    return Container(
      decoration: BoxDecoration(
          gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.8),
          Colors.black.withValues(alpha: 0),
        ],
      )),
      child: Padding(
        padding: MediaQuery.paddingOf(context).copyWith(bottom: 0, top: 0),
        child: Container(
          alignment: Alignment.topCenter,
          child: Column(
            children: [
              const Align(
                alignment: Alignment.topCenter,
                child: DefaultTitleBar(),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  spacing: 16,
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: () => minimizePlayer(context),
                      icon: const Icon(
                        IconsaxPlusLinear.arrow_down_1,
                        size: 24,
                      ),
                    ),
                    if (currentItem != null)
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: maxHeight,
                                ),
                                child: ItemLogo(
                                  item: currentItem,
                                  imageAlignment: Alignment.topLeft,
                                  textStyle: Theme.of(context).textTheme.headlineLarge,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    Consumer(
                      builder: (context, ref, _) {
                        final tempSubs = ref.watch(smartRewindProvider.select((v) => v.tempSubtitlesActive));
                        if (!tempSubs) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ActionChip(
                            avatar: const Icon(IconsaxPlusLinear.subtitle, size: 16),
                            label: const Text('Temp subs'),
                            onPressed: () {
                              resetTimer();
                              unawaited(ref.read(smartRewindProvider.notifier).restoreNow());
                            },
                          ),
                        );
                      },
                    ),
                    Tooltip(
                      message: 'What did they say? (-10s + temp subs)',
                      child: IconButton(
                        onPressed: () {
                          resetTimer();
                          unawaited(ref.read(smartRewindProvider.notifier).trigger());
                        },
                        icon: const Icon(IconsaxPlusLinear.message_question),
                      ),
                    ),
                    Consumer(
                      builder: (context, ref, _) {
                        final sleepTimer = ref.watch(sleepTimerProvider);
                        if (!sleepTimer.isActive) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: ActionChip(
                            avatar: const Icon(IconsaxPlusLinear.timer_1, size: 16),
                            label: Text(sleepTimer.shortLabel),
                            onPressed: () {
                              resetTimer();
                              showSleepTimerDialog(context);
                            },
                          ),
                        );
                      },
                    ),
                    if (initInputDevice == InputDevice.touch)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: "Lock controls",
                            child: IconButton(
                              onPressed: () => ref.read(videoPlayerLockedProvider.notifier).state = true,
                              icon: const Icon(IconsaxPlusLinear.lock_1),
                            ),
                          ),
                          Tooltip(
                            message: context.localized.stop,
                            child: IconButton(
                              onPressed: () => closePlayer(),
                              icon: const Icon(IconsaxPlusLinear.close_square),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget bottomButtons(BuildContext context) {
    return Consumer(builder: (context, ref, child) {
      final playing = ref.watch(mediaPlaybackProvider.select((state) => state.playing));
      final bitRateOptions = ref.watch(playBackModel.select((value) => value?.bitRateOptions));
      final isPhone = AdaptiveLayout.viewSizeOf(context) == ViewSize.phone;
      return Container(
        key: _bottomControlsKey,
        decoration: BoxDecoration(
            gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            Colors.black.withValues(alpha: 0.8),
            Colors.black.withValues(alpha: 0),
          ],
        )),
        child: Padding(
          padding: MediaQuery.paddingOf(context).add(
            EdgeInsets.symmetric(horizontal: isPhone ? 8 : 16).copyWith(bottom: 12),
          ),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: isPhone ? 8 : 12),
                child: Consumer(
                  builder: (context, ref, child) {
                    final mediaPlayback = ref.watch(mediaPlaybackProvider);
                    return RepaintBoundary(child: progressBar(mediaPlayback));
                  },
                ),
              ),
              const SizedBox(height: 8),
              _playbackButtons(context, ref, playing, bitRateOptions?.isNotEmpty == true),
            ],
          ),
        ),
      );
    });
  }

  Widget _playbackButtons(BuildContext context, WidgetRef ref, bool playing, bool hasQualityOptions) {
    final viewSize = AdaptiveLayout.viewSizeOf(context);
    final isPhone = viewSize == ViewSize.phone;
    final touchLayout = initInputDevice == InputDevice.touch && !AdaptiveLayout.isDesktop(context);
    final leading = <Widget>[
      IconButton(
        onPressed: () => showVideoPlayerOptions(context, () => minimizePlayer(context)),
        icon: const Icon(IconsaxPlusLinear.more),
      ),
      if (viewSize == ViewSize.tablet || (touchLayout && viewSize >= ViewSize.desktop)) ...[
        IconButton(onPressed: () => showSubSelection(context), icon: const Icon(IconsaxPlusLinear.subtitle)),
        IconButton(onPressed: () => showAudioSelection(context), icon: const Icon(IconsaxPlusLinear.audio_square)),
      ],
      if (!touchLayout && viewSize >= ViewSize.desktop) ...[
        Flexible(
          child: ElevatedButton.icon(
            onPressed: () => showSubSelection(context),
            icon: const Icon(IconsaxPlusLinear.subtitle),
            label: Text(
              ref
                      .watch(
                        playBackModel.select((value) {
                          final language = value?.mediaStreams?.currentSubStream?.language;
                          return language?.isEmpty == true ? context.localized.off : language;
                        }),
                      )
                      ?.capitalize() ??
                  "",
              maxLines: 1,
            ),
          ),
        ),
        Flexible(
          child: ElevatedButton.icon(
            onPressed: () => showAudioSelection(context),
            icon: const Icon(IconsaxPlusLinear.audio_square),
            label: Text(
              ref
                      .watch(
                        playBackModel.select((value) {
                          final language = value?.mediaStreams?.currentAudioStream?.language;
                          return language?.isEmpty == true ? context.localized.off : language;
                        }),
                      )
                      ?.capitalize() ??
                  "",
              maxLines: 1,
            ),
          ),
        ),
      ],
    ];
    final transport = <Widget>[
      previousButton,
      if (!isPhone) previousChapterButton(ref),
      seekBackwardButton(ref),
      IconButton.filledTonal(
        iconSize: isPhone ? 32 : 38,
        onPressed: () {
          ref.read(videoPlayerProvider).playOrPause();
        },
        icon: Icon(playing ? IconsaxPlusBold.pause : IconsaxPlusBold.play),
      ),
      seekForwardButton(ref),
      if (!isPhone) nextChapterButton(ref),
      nextVideoButton,
    ];
    final trailing = <Widget>[
      if (initInputDevice == InputDevice.pointer || AdaptiveLayout.of(context).isDesktop)
        Tooltip(
          message: context.localized.stop,
          child: IconButton(onPressed: () => closePlayer(), icon: const Icon(IconsaxPlusLinear.close_square)),
        ),
      if (!touchLayout && !isPhone) const Spacer(),
      if (pipPlatformSupported &&
          (MediaQuery.orientationOf(context) == Orientation.landscape ||
              AdaptiveLayout.layoutOf(context) >= ViewSize.tablet))
        IconButton(
          tooltip: context.localized.pictureInPictureTitle,
          onPressed: () => enterPlayerPip(context, ref),
          icon: const Icon(IconsaxPlusLinear.screenmirroring),
        ),
      if (!AdaptiveLayout.of(context).isDesktop && !kIsWeb)
        Tooltip(
          message: "Rotate screen",
          child: IconButton(
            onPressed: () {
              resetTimer();
              final current = MediaQuery.orientationOf(context);
              final target = current == Orientation.portrait ? Orientation.landscape : Orientation.portrait;
              ref.read(playerOrientationOverrideProvider.notifier).state = target;
              SystemChrome.setPreferredOrientations(
                target == Orientation.landscape
                    ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
                    : const [DeviceOrientation.portraitUp],
              );
            },
            icon: const Icon(Icons.screen_rotation_rounded),
          ),
        ),
      if (!isPhone && hasQualityOptions && ref.read(videoPlayerProvider).hasPlayer)
        Tooltip(
          message: context.localized.qualityOptionsTitle,
          child: IconButton(
            onPressed: () => openQualityOptions(context),
            icon: const Icon(IconsaxPlusLinear.speedometer),
          ),
        ),
      if ((initInputDevice == InputDevice.pointer || AdaptiveLayout.of(context).isDesktop) &&
          AdaptiveLayout.viewSizeOf(context) > ViewSize.phone) ...[
        VideoVolumeSlider(onChanged: () => resetTimer()),
        const FullScreenButton(),
      ],
    ];

    if (touchLayout) {
      return SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 2,
          runSpacing: 4,
          children: [...leading, ...transport, ...trailing],
        ),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: isPhone ? 2 : 6,
      children: [
        Flexible(child: Row(spacing: 4, children: leading)),
        ...transport,
        Flexible(
          child: Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 8, children: trailing),
        ),
      ],
    );
  }

  Widget progressBar(MediaPlaybackModel mediaPlayback) {
    return Consumer(
      builder: (context, ref, child) {
        final playbackModel = ref.watch(playBackModel);
        final item = playbackModel?.item;
        final List<String?> details = [
          item?.label(context.localized),
          context.localized.endsAt(DateTime.now().add(Duration(
            milliseconds: (mediaPlayback.duration.inMilliseconds - mediaPlayback.position.inMilliseconds) ~/
                ref.read(playbackRateProvider),
          )))
        ];
        return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    details.nonNulls.join(' - '),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (playbackModel != null)
                  InkWell(
                    onTap: () => showVideoPlaybackInformation(context),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Text(
                          playbackModel.label(context) ?? "",
                        ),
                      ),
                    ),
                  ),
                if (item != null) ...{
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Text(
                        item.streamModel?.mediaInfoTag ?? "",
                      ),
                    ),
                  ),
                },
              ].addPadding(const EdgeInsets.symmetric(horizontal: 4)),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 25,
              child: VideoProgressBar(
                duration: mediaPlayback.duration,
                position: mediaPlayback.position,
                buffer: mediaPlayback.buffer,
                buffering: mediaPlayback.buffering,
                timerReset: () => timer.reset(),
                onPositionChanged: (position) => ref.read(videoPlayerProvider).seek(position),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  mediaPlayback.position.readAbleDuration,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Text(
                  "-${(mediaPlayback.duration - mediaPlayback.position).readAbleDuration}",
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget get previousButton {
    return Consumer(
      builder: (context, ref, child) {
        final previousVideo = ref.watch(playBackModel.select((value) => value?.previousVideo));
        return Tooltip(
          message: previousVideo?.detailedName(context.localized) ?? "",
          textAlign: TextAlign.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge,
          child: IconButton(
            onPressed: loadPreviousVideo(ref, video: previousVideo),
            iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 24 : 30,
            icon: const Icon(
              IconsaxPlusLinear.backward,
            ),
          ),
        );
      },
    );
  }

  Function()? loadPreviousVideo(WidgetRef ref, {ItemBaseModel? video}) {
    final previousVideo = video ?? ref.read(playBackModel.select((value) => value?.previousVideo));
    final buffering = ref.read(mediaPlaybackProvider.select((value) => value.buffering));
    return previousVideo != null && !buffering ? () => ref.read(playbackModelHelper).loadNewVideo(previousVideo) : null;
  }

  Widget get nextVideoButton {
    return Consumer(
      builder: (context, ref, child) {
        final nextVideo = ref.watch(playBackModel.select((value) => value?.nextVideo));
        return Tooltip(
          message: nextVideo?.detailedName(context.localized) ?? "",
          textAlign: TextAlign.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge,
          child: IconButton(
            onPressed: loadNextVideo(ref, video: nextVideo),
            iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 24 : 30,
            icon: const Icon(
              IconsaxPlusLinear.forward,
            ),
          ),
        );
      },
    );
  }

  Function()? loadNextVideo(WidgetRef ref, {ItemBaseModel? video}) {
    final nextVideo = video ?? ref.read(playBackModel.select((value) => value?.nextVideo));
    final buffering = ref.read(mediaPlaybackProvider.select((value) => value.buffering));
    return nextVideo != null && !buffering ? () => ref.read(playbackModelHelper).loadNewVideo(nextVideo) : null;
  }

  Widget seekBackwardButton(WidgetRef ref) {
    final backwardSpeed =
        ref.read(userProvider.select((value) => value?.userSettings?.skipBackDuration.inSeconds ?? 30));
    return IconButton(
      onPressed: () => seekBack(ref, seconds: backwardSpeed),
      tooltip: "-$backwardSpeed",
      iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 32 : 40,
      icon: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            IconsaxPlusBroken.refresh,
            size: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 36 : 45,
          ),
          Transform.translate(
            offset: const Offset(0, 1),
            child: Text(
              "-$backwardSpeed",
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget seekForwardButton(WidgetRef ref) {
    final forwardSpeed =
        ref.read(userProvider.select((value) => value?.userSettings?.skipForwardDuration.inSeconds ?? 30));
    return IconButton(
      onPressed: () => seekForward(ref, seconds: forwardSpeed),
      tooltip: forwardSpeed.toString(),
      iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 32 : 40,
      icon: Stack(
        alignment: Alignment.center,
        children: [
          Transform.flip(
            flipX: true,
            child: Icon(
              IconsaxPlusBroken.refresh,
              size: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 36 : 45,
            ),
          ),
          Transform.translate(
            offset: const Offset(0, 1),
            child: Text(
              forwardSpeed.toString(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget nextChapterButton(WidgetRef ref) {
    if (AdaptiveLayout.viewSizeOf(context) < ViewSize.tablet) {
      return const SizedBox.shrink();
    }
    return Consumer(builder: (context, ref2, child) {
      final chapters = ref2.watch(playBackModel.select((value) => value?.chapters)) ?? [];
      final position = ref2.watch(mediaPlaybackProvider.select((value) => value.position));
      final enabled = chapters.nextChapter(position) != null;
      return IconButton(
        onPressed: enabled ? () => _nextChapter(ref2) : null,
        iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 24 : 30,
        tooltip: context.localized.nextChapter,
        icon: const Icon(IconsaxPlusLinear.arrow_right_1),
      );
    });
  }

  Widget previousChapterButton(WidgetRef ref) {
    if (AdaptiveLayout.viewSizeOf(context) < ViewSize.tablet) {
      return const SizedBox.shrink();
    }
    return Consumer(builder: (context, ref2, child) {
      final chapters = ref2.watch(playBackModel.select((value) => value?.chapters));
      final enabled = chapters?.isNotEmpty == true;
      return IconButton(
        onPressed: enabled ? () => _previousChapter(ref2) : null,
        iconSize: AdaptiveLayout.viewSizeOf(context) == ViewSize.phone ? 24 : 30,
        tooltip: context.localized.prevChapter,
        icon: const Icon(IconsaxPlusLinear.arrow_left_3),
      );
    });
  }

  void _previousChapter(WidgetRef ref) {
    final chapters = ref.read(playBackModel.select((value) => value?.chapters)) ?? [];
    final position = ref.read(mediaPlaybackProvider).position;
    final target = chapters.previousChapter(position);
    if (target == null) return;
    ref.read(videoPlayerProvider).seek(target.startPosition);
    resetTimer();
  }

  void _nextChapter(WidgetRef ref) {
    final chapters = ref.read(playBackModel.select((value) => value?.chapters)) ?? [];
    final position = ref.read(mediaPlaybackProvider).position;
    final next = chapters.nextChapter(position);
    if (next == null) return;
    ref.read(videoPlayerProvider).seek(next.startPosition);
    resetTimer();
  }

  void _checkAutoSkipSegment(Duration position, MediaSegmentsModel? mediaSegments) {
    final segment = mediaSegments?.atPosition(position);
    if (segment == null) {
      _lastAutoSkippedSegmentId = null;
      return;
    }
    final visibility = segment.visibility(position, force: showOverlay);
    if (visibility == SegmentVisibility.hidden) return;
    final segmentSkipType = ref.read(videoPlayerSettingsProvider).segmentSkipSettings[segment.type];
    final segmentId = '${segment.type.name}_${segment.start.inMilliseconds}';
    final skippedSegments = ref.read(mediaPlaybackProvider).skippedSegments;
    final wasSkipped = skippedSegments.contains(segmentId);
    final player = ref.read(videoPlayerProvider);
    final autoSkip = (segmentSkipType == SegmentSkip.skip ||
            (segmentSkipType == SegmentSkip.skipOnce && !wasSkipped)) &&
        player.lastState?.buffering == false;
    if (autoSkip && _lastAutoSkippedSegmentId != segmentId) {
      _lastAutoSkippedSegmentId = segmentId;
      skipToSegmentEnd(segment, segmentId);
    }
  }

  void skipToSegmentEnd(MediaSegment? mediaSegment, String? segmentId) {
    final end = mediaSegment?.end;
    if (end != null) {
      resetTimer();
      ref.read(videoPlayerProvider).seek(end);

      if (segmentId != null && mounted) {
        final currentSkipped = ref.read(mediaPlaybackProvider).skippedSegments;
        ref.read(mediaPlaybackProvider.notifier).update(
              (state) => state.copyWith(
                skippedSegments: {...currentSkipped, segmentId},
              ),
            );
      }
    }
  }

  void seekBack(WidgetRef ref, {int seconds = 15}) {
    _seek(ref, -seconds);
  }

  void seekForward(WidgetRef ref, {int seconds = 15}) {
    _seek(ref, seconds);
  }

  void _seek(WidgetRef ref, int seconds) {
    final mediaPlayback = ref.read(mediaPlaybackProvider);
    resetTimer();
    final newPosition = (mediaPlayback.position.inSeconds + seconds).clamp(0, mediaPlayback.duration.inSeconds);
    ref.read(videoPlayerProvider).seek(Duration(seconds: newPosition));
  }

  void stepBack(WidgetRef ref) {
    _step(ref, -1);
  }

  void stepForward(WidgetRef ref) {
    _step(ref, 1);
  }

  void _step(WidgetRef ref, int frames) {
    final mediaPlayback = ref.read(mediaPlaybackProvider);
    final videoStreams = ref.read(playBackModel.select((value) => value?.mediaStreams?.videoStreams));
    final framerate = videoStreams != null && videoStreams.isNotEmpty ? videoStreams.first.frameRate : null;
    if (framerate == null || framerate == 0) return;

    final step = ((1000000.0 / framerate) * frames).round();
    resetTimer();
    final newPosition = (mediaPlayback.position.inMicroseconds + step).clamp(0, mediaPlayback.duration.inMicroseconds);
    ref.read(videoPlayerProvider).seek(Duration(microseconds: newPosition));
  }

  void seekBackWithIndicator() {
    _seekController.seekBack();
  }

  void seekForwardWithIndicator() {
    _seekController.seekForward();
  }

  void toggleOverlay({bool? value}) {
    if (showOverlay == (value ?? !showOverlay)) return;
    setState(() => showOverlay = (value ?? !showOverlay));
    resetTimer();

    final desiredMode = showOverlay ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky;

    if (_currentSystemUiMode != desiredMode) {
      _currentSystemUiMode = desiredMode;
      SystemChrome.setEnabledSystemUIMode(desiredMode, overlays: []);
    }

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ));
  }

  void minimizePlayer(BuildContext context) {
    if (_isClosing) return;
    final route = ModalRoute.of(context);
    clearOverlaySettings();
    ref.read(mediaPlaybackProvider.notifier).update((state) => state.copyWith(state: VideoPlayerState.minimized));
    if (route != null && route.isActive) {
      final navigator = route.navigator ?? Navigator.of(context);
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }
  }

  void resetTimer() => timer.reset();

  Future<void> closePlayer() async {
    if (_isClosing) return;
    _isClosing = true;
    final route = ModalRoute.of(context);
    clearOverlaySettings();
    // Kick off stop immediately without blocking the player pop on network I/O
    // (which left a black disposed screen and caused double-taps to pop HomeRoute).
    unawaited(ref.read(videoPlayerProvider).stop().catchError((_) {}));
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || route == null || !route.isActive) return;
    final navigator = route.navigator ?? Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  Future<void> clearOverlaySettings() async {
    toggleOverlay(value: true);
    _currentSystemUiMode = SystemUiMode.edgeToEdge;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (initInputDevice != InputDevice.pointer) {
      resetAppScreenBrightness();
    } else {
      disableFullScreen();
    }

    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarIconBrightness: ref.read(clientSettingsProvider.select((value) => value.statusBarBrightness(context))),
    ));

    timer.cancel();
    _unlockHintTimer.cancel();
    ref.read(videoPlayerLockedProvider.notifier).state = false;
    ref.read(playerOrientationOverrideProvider.notifier).state = null;
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    ref.read(smartRewindProvider.notifier).clear();
  }

  Future<void> disableFullScreen() async {
    resetTimer();
    if (AdaptiveLayout.of(context).isDesktop && defaultTargetPlatform != TargetPlatform.macOS) {
      fullScreenHelper.closeFullScreen(ref);
    }
  }

  void setVolume(PointerEvent event) {
    if (event is PointerScrollEvent) {
      if (event.scrollDelta.dy > 0) {
        ref.read(videoPlayerSettingsProvider.notifier).steppedVolume(-5);
      } else {
        ref.read(videoPlayerSettingsProvider.notifier).steppedVolume(5);
      }
    }
  }

  void _activateSpeedBoost() {
    if (_speedBoostActive) return;

    final settings = ref.read(videoPlayerSettingsProvider);
    if (!settings.enableSpeedBoost) return;

    _originalSpeed = ref.read(playbackRateProvider);
    _speedBoostActive = true;
    ref.read(videoPlayerProvider).setSpeed(settings.speedBoostRate);
    ref.read(playbackRateProvider.notifier).state = settings.speedBoostRate;
  }

  void _deactivateSpeedBoost() {
    if (!_speedBoostActive) return;

    _speedBoostActive = false;
    if (_originalSpeed != null) {
      ref.read(videoPlayerProvider).setSpeed(_originalSpeed!);
      ref.read(playbackRateProvider.notifier).state = _originalSpeed!;
      _originalSpeed = null;
    }
  }

  // --- Keyboard Speed Boost Handler (Desktop) ---

  KeyEventResult _handleSpacebarEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      return KeyEventResult.handled;
    } else if (event is KeyRepeatEvent) {
      final isPlaying = ref.read(mediaPlaybackProvider.select((value) => value.playing));
      if (isPlaying) {
        _activateSpeedBoost();
      }
      return KeyEventResult.handled;
    } else if (event is KeyUpEvent) {
      if (_speedBoostActive) {
        _deactivateSpeedBoost();
      } else {
        ref.read(videoPlayerProvider).playOrPause();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // --- Touch Gesture Handlers (Mobile) ---

  void _handleDoubleTapDown(TapDownDetails details) {
    final doubleTapSeekEnabled = ref.read(videoPlayerSettingsProvider.select((value) => value.enableDoubleTapSeek));
    if (doubleTapSeekEnabled) {
      _doubleTapPosition = details.globalPosition;
    }
  }

  void _handleDoubleTapSeek() {
    final doubleTapSeekEnabled = ref.read(videoPlayerSettingsProvider.select((value) => value.enableDoubleTapSeek));
    if (!doubleTapSeekEnabled) return;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final tapX = _doubleTapPosition?.dx ?? screenWidth / 2;
    final zoneThird = screenWidth / 3;

    if (tapX < zoneThird) {
      seekBackWithIndicator();
    } else if (tapX > zoneThird * 2) {
      seekForwardWithIndicator();
    } else {
      ref.read(videoPlayerProvider).playOrPause();
    }
    _doubleTapPosition = null;
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    final settings = ref.read(videoPlayerSettingsProvider);
    final isPlaying = ref.read(mediaPlaybackProvider.select((value) => value.playing));
    if (settings.enableSpeedBoost && isPlaying) {
      _activateSpeedBoost();
    }
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    _deactivateSpeedBoost();
  }

  Future<void> _handleVerticalDragStart(DragStartDetails details) async {
    final settings = ref.read(videoPlayerSettingsProvider);
    if (!settings.enableEdgeGestures) return;

    final size = MediaQuery.sizeOf(context);
    final x = details.globalPosition.dx;
    final y = details.globalPosition.dy;
    // Safety margin of 10% top/bottom to avoid accidental system gestures (notification tray, home bar)
    if (y < size.height * 0.1 || y > size.height * 0.9) {
      _vDragSide = null;
      return;
    }

    final isLeft = x < size.width / 2;
    final isBrightness = settings.reverseEdgeGestures ? !isLeft : isLeft;
    final generation = ++_vDragGeneration;

    _vDragSide = isBrightness ? 'brightness' : 'volume';
    _vDragStartValue = null;
    _vDragLastValue = null;
    _vDragPendingDelta = 0.0;
    _vDragEnded = false;

    double initialValue;
    if (isBrightness) {
      final currentBrightness = await getAppScreenBrightness();
      if (!mounted || generation != _vDragGeneration) return;
      initialValue = (currentBrightness ?? settings.screenBrightness ?? 0.5).clamp(0.0, 1.0).toDouble();
    } else {
      double? currentVolume;
      if (!kIsWeb && {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform)) {
        try {
          currentVolume = await VolumeController.instance.getVolume();
        } catch (_) {
          currentVolume = null;
        }
      }
      if (!mounted || generation != _vDragGeneration) return;
      initialValue = (currentVolume ?? (settings.internalVolume / 100)).clamp(0.0, 1.0).toDouble();
    }

    _vDragStartValue = initialValue;
    _vDragLastValue = initialValue;

    if (_vDragPendingDelta != 0.0) {
      final pending = _vDragPendingDelta;
      _vDragPendingDelta = 0.0;
      _applyVerticalDragDelta(pending);
    }

    if (_vDragEnded) {
      _handleVerticalDragCancel();
    }
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    if (_vDragSide == null || details.primaryDelta == null) return;

    final screenHeight = MediaQuery.sizeOf(context).height;
    if (screenHeight <= 0) return;
    // Slide up to increase, down to decrease (details.primaryDelta is positive when sliding down).
    final travelHeight = math.min(screenHeight * 0.65, 320.0);
    final delta = -details.primaryDelta! / travelHeight;

    if (_vDragStartValue == null || _vDragLastValue == null) {
      _vDragPendingDelta += delta;
      return;
    }

    _applyVerticalDragDelta(delta);
  }

  void _applyVerticalDragDelta(double delta) {
    if (_vDragSide == null || _vDragLastValue == null) return;
    final newValue = (_vDragLastValue! + delta).clamp(0.0, 1.0).toDouble();
    if (newValue == _vDragLastValue) return;
    _vDragLastValue = newValue;

    if (_vDragSide == 'brightness') {
      ref.read(videoPlayerSettingsProvider.notifier).setScreenBrightness(newValue);
    } else {
      ref.read(videoPlayerSettingsProvider.notifier).setVolume(newValue * 100);
    }
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    if (_vDragSide != null && _vDragStartValue == null && _vDragPendingDelta != 0.0) {
      _vDragEnded = true;
      return;
    }
    _handleVerticalDragCancel();
  }

  void _handleVerticalDragCancel() {
    _vDragGeneration++;
    _vDragSide = null;
    _vDragStartValue = null;
    _vDragLastValue = null;
    _vDragPendingDelta = 0.0;
    _vDragEnded = false;
  }

  void _toggleSubtitles() {
    final playbackModel = ref.read(playBackModel);
    final player = ref.read(videoPlayerProvider);
    final subStreams = playbackModel?.subStreams;

    if (subStreams == null || subStreams.isEmpty) return;

    // Filter out the "off" track (index == -1)
    final availableSubtitles = subStreams.where((s) => s.index != -1).toList();
    if (availableSubtitles.isEmpty) return;

    final currentIndex = playbackModel?.mediaStreams?.defaultSubStreamIndex ?? -1;
    if (currentIndex != -1) {
      // Subtitles are ON -> Turn OFF and remember this index
      _lastSelectedSubtitleIndex = currentIndex;
      _setSubtitleTrack(SubStreamModel.no(), playbackModel, player);
    } else {
      // Subtitles are OFF -> Turn ON
      if (_lastSelectedSubtitleIndex != null) {
        // Use the last selected index
        final lastSub = subStreams.firstWhere(
          (s) => s.index == _lastSelectedSubtitleIndex,
          orElse: () => availableSubtitles.first,
        );
        _setSubtitleTrack(lastSub, playbackModel, player);
      } else if (availableSubtitles.length == 1) {
        // If only one subtitle is available, just use it
        _setSubtitleTrack(availableSubtitles.first, playbackModel, player);
      } else {
        // Multiple subtitles and no last selection -> Show selection dialog
        showSubSelection(context).then((_) {
          if (!mounted) return;
          final newModel = ref.read(playBackModel);
          final selectedIndex = newModel?.mediaStreams?.defaultSubStreamIndex;
          if (selectedIndex != null && selectedIndex != -1) {
            _lastSelectedSubtitleIndex = selectedIndex;
          }
        });
      }
    }
  }

  void _setSubtitleTrack(SubStreamModel subModel, PlaybackModel? playbackModel, dynamic player) async {
    if (playbackModel == null) return;
    final newModel = await playbackModel.setSubtitle(subModel, player);
    ref.read(playBackModel.notifier).update((state) => newModel);
    if (newModel != null) {
      await ref.read(playbackModelHelper).shouldReload(newModel);
    }
  }

  bool _onKey(VideoHotKeys value) {
    final mediaSegments = ref.read(playBackModel.select((value) => value?.mediaSegments));
    final position = ref.read(mediaPlaybackProvider).position;
    final playing = ref.read(mediaPlaybackProvider.select((value) => value.playing));
    final subtitlesEnabled = ref.read(playBackModel)?.mediaStreams?.defaultSubStreamIndex != null &&
        ref.read(playBackModel)!.mediaStreams!.defaultSubStreamIndex != -1;

    MediaSegment? segment = mediaSegments?.atPosition(position);

    final volume = ref.read(videoPlayerSettingsProvider.select((value) => value.volume));

    switch (value) {
      case VideoHotKeys.playPause:
        if (_speedBoostActive) {
          return false;
        }
        ref.read(videoPlayerProvider).playOrPause();
        return true;
      case VideoHotKeys.volumeUp:
        resetTimer();
        ref.read(videoPlayerSettingsProvider.notifier).steppedVolume(5);
        return true;
      case VideoHotKeys.volumeDown:
        resetTimer();
        ref.read(videoPlayerSettingsProvider.notifier).steppedVolume(-5);
        return true;
      case VideoHotKeys.speedUp:
        resetTimer();
        ref.read(videoPlayerSettingsProvider.notifier).steppedSpeed(0.1);
        return true;
      case VideoHotKeys.speedDown:
        resetTimer();
        ref.read(videoPlayerSettingsProvider.notifier).steppedSpeed(-0.1);
        return true;
      case VideoHotKeys.fullScreen:
        fullScreenHelper.toggleFullScreen(ref);
        return true;
      case VideoHotKeys.skipMediaSegment:
        if (segment != null) {
          skipToSegmentEnd(segment, null);
        }
        return true;
      case VideoHotKeys.exit:
        if (ModalRoute.of(context)?.isCurrent == true) {
          closePlayer();
          return true;
        }
        return false;

      case VideoHotKeys.mute:
        if (volume != 0) {
          previousVolume = volume;
        }
        ref.read(videoPlayerSettingsProvider.notifier).setVolume(volume == 0 ? (previousVolume ?? 100) : 0);
        return true;
      case VideoHotKeys.nextVideo:
        loadNextVideo(ref)?.call();
        return true;
      case VideoHotKeys.prevVideo:
        loadPreviousVideo(ref)?.call();
        return true;
      case VideoHotKeys.nextChapter:
        ref.read(videoPlayerSettingsProvider.notifier).nextChapter();
        return true;
      case VideoHotKeys.prevChapter:
        ref.read(videoPlayerSettingsProvider.notifier).prevChapter();
        return true;
      case VideoHotKeys.toggleSubtitles:
        _toggleSubtitles();
        return true;
      case VideoHotKeys.subtitleOffsetBackward:
        if (!subtitlesEnabled) return false;
        ref.read(subtitleTimingOffsetProvider.notifier).update((state) => state + const Duration(milliseconds: -250));
        ref.read(videoPlayerProvider).shiftSubtitleOffset(const Duration(milliseconds: -250));
        return true;
      case VideoHotKeys.subtitleOffsetForward:
        if (!subtitlesEnabled) return false;
        ref.read(subtitleTimingOffsetProvider.notifier).update((state) => state + const Duration(milliseconds: 250));
        ref.read(videoPlayerProvider).shiftSubtitleOffset(const Duration(milliseconds: 250));
        return true;
      case VideoHotKeys.seekForwardInstant:
        final seekForwardSeconds =
            ref.read(userProvider.select((value) => value?.userSettings?.skipForwardDuration.inSeconds ?? 30));
        seekForward(ref, seconds: seekForwardSeconds);
        return true;
      case VideoHotKeys.seekBackInstant:
        final seekBackSeconds =
            ref.read(userProvider.select((value) => value?.userSettings?.skipBackDuration.inSeconds ?? 30));
        seekBack(ref, seconds: seekBackSeconds);
        return true;
      case VideoHotKeys.stepForward:
        playing ? ref.read(videoPlayerProvider).playOrPause() : stepForward(ref);
        return true;
      case VideoHotKeys.stepBack:
        playing ? ref.read(videoPlayerProvider).playOrPause() : stepBack(ref);
        return true;
      default:
        return false;
    }
  }
}

class _MobileSkipCircleButton extends StatelessWidget {
  final IconData icon;
  final int seconds;
  final String tooltip;
  final VoidCallback onTap;

  const _MobileSkipCircleButton({
    required this.icon,
    required this.seconds,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          width: 56,
          height: 56,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: 36, color: FladderPalette.textPrimary),
              IgnorePointer(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '$seconds',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: FladderPalette.textPrimary,
                      fontFeatures: AppleHig.tabularNumbers,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
