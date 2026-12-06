import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/items/season_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/connectivity_provider.dart' show offlineStateProvider;
import 'package:fladder/providers/seerr/seerr_request_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/seerr/seerr_media_management.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/seerr_helpers.dart';

/// Opens the unified Seasons & Seerr Request bottom sheet (`04 · Seasons & Seerr Sheet`).
/// Returns the selected local season number if the user tapped an available season to switch to it.
Future<int?> showSeasonsSeerrSheet({
  required BuildContext context,
  required String seriesTitle,
  required List<SeasonModel> librarySeasons,
  required int? activeSeasonNumber,
  SeerrDashboardPosterModel? seerrPoster,
  VoidCallback? onSeerrMutated,
}) {
  AppleHig.selectionHaptic();
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: FladderPalette.surface1,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => FladderDarkScope(
      child: _SeasonsSeerrSheetContent(
        seriesTitle: seriesTitle,
        librarySeasons: librarySeasons,
        activeSeasonNumber: activeSeasonNumber,
        seerrPoster: seerrPoster,
        onSeerrMutated: onSeerrMutated,
      ),
    ),
  );
}

class _SeasonsSeerrSheetContent extends ConsumerStatefulWidget {
  final String seriesTitle;
  final List<SeasonModel> librarySeasons;
  final int? activeSeasonNumber;
  final SeerrDashboardPosterModel? seerrPoster;
  final VoidCallback? onSeerrMutated;

  const _SeasonsSeerrSheetContent({
    required this.seriesTitle,
    required this.librarySeasons,
    required this.activeSeasonNumber,
    required this.seerrPoster,
    this.onSeerrMutated,
  });

  @override
  ConsumerState<_SeasonsSeerrSheetContent> createState() => _SeasonsSeerrSheetContentState();
}

class _SeasonsSeerrSheetContentState extends ConsumerState<_SeasonsSeerrSheetContent> {
  bool _initializing = false;
  bool _submitting = false;
  String? _initError;

  @override
  void initState() {
    super.initState();
    if (widget.seerrPoster != null) {
      _initializing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _initializeSeerr());
    }
  }

  Future<void> _initializeSeerr() async {
    final poster = widget.seerrPoster;
    if (!mounted || poster == null) return;
    setState(() {
      _initializing = true;
      _initError = null;
    });
    try {
      await ref.read(seerrRequestProvider.notifier).initialize(poster);
    } catch (e) {
      if (mounted) {
        _initError = 'Could not load Seerr request options.';
      }
    } finally {
      if (mounted) {
        setState(() => _initializing = false);
      }
    }
  }

  double? _seasonDownloadProgress(SeerrMediaInfo? mediaInfo, int seasonNumber) {
    final downloads = [
      ...?mediaInfo?.downloadStatus,
      ...?mediaInfo?.downloadStatus4k,
    ].where((d) => d.episode?.seasonNumber == seasonNumber).toList();
    if (downloads.isEmpty) return null;
    double total = 0;
    double left = 0;
    for (final d in downloads) {
      final sz = d.size ?? 0;
      if (sz > 0) {
        total += sz;
        left += (d.sizeLeft ?? 0).clamp(0, sz);
      }
    }
    if (total <= 0) return null;
    return (((total - left) / total) * 100).clamp(0, 100);
  }

  Future<void> _showQualityPicker(
    BuildContext context,
    SeerrRequestModel reqState, {
    required bool canToggle4k,
    required bool canPickProfile,
  }) async {
    final notifier = ref.read(seerrRequestProvider.notifier);
    final profiles =
        canPickProfile ? (reqState.selectedSonarrServer?.profiles ?? const <SeerrServiceProfile>[]) : const <SeerrServiceProfile>[];
    if (!canToggle4k && profiles.isEmpty) return;

    AppleHig.selectionHaptic();
    if (AppleHig.isApplePlatform(context)) {
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (popupContext) => FladderDarkScope(
          child: CupertinoActionSheet(
            title: const Text('Quality & Profile'),
            actions: [
              if (canToggle4k)
                CupertinoActionSheetAction(
                  onPressed: () {
                    notifier.toggle4k(!reqState.use4k);
                    Navigator.of(popupContext).pop();
                  },
                  child: Text(reqState.use4k ? 'Switch to Standard (1080p)' : 'Switch to 4K'),
                ),
              for (final profile in profiles)
                CupertinoActionSheetAction(
                  onPressed: () {
                    notifier.selectProfile(profile);
                    Navigator.of(popupContext).pop();
                  },
                  child: Text(
                    profile.id == reqState.selectedProfile?.id
                        ? '✓ ${profile.name ?? 'Profile ${profile.id}'}'
                        : (profile.name ?? 'Profile ${profile.id}'),
                  ),
                ),
            ],
            cancelButton: CupertinoActionSheetAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(popupContext).pop(),
              child: const Text('Cancel'),
            ),
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: FladderPalette.surface1,
      builder: (popupContext) => FladderDarkScope(
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              if (canToggle4k)
                ListTile(
                  title: Text(reqState.use4k ? 'Switch to Standard (1080p)' : 'Switch to 4K'),
                  onTap: () {
                    notifier.toggle4k(!reqState.use4k);
                    Navigator.of(popupContext).pop();
                  },
                ),
              for (final profile in profiles)
                ListTile(
                  title: Text(profile.name ?? 'Profile ${profile.id}'),
                  trailing: profile.id == reqState.selectedProfile?.id
                      ? const Icon(LucideIcons.check, size: 18, color: FladderPalette.accent)
                      : null,
                  onTap: () {
                    notifier.selectProfile(profile);
                    Navigator.of(popupContext).pop();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submit(BuildContext context, List<int> selectedToRequest) async {
    if (_submitting || _initializing || selectedToRequest.isEmpty) return;
    final expectedPoster = widget.seerrPoster;
    final activePoster = ref.read(seerrRequestProvider).poster;
    if (expectedPoster == null ||
        activePoster?.tmdbId != expectedPoster.tmdbId ||
        activePoster?.type != SeerrMediaType.tvshow) {
      if (context.mounted) {
        FladderSnack.show('Seerr request context changed. Please retry.', context: context);
      }
      return;
    }
    setState(() => _submitting = true);
    AppleHig.mediumHaptic();
    try {
      final result = await ref.read(seerrRequestProvider.notifier).submitRequest(
            seasonsOverride: selectedToRequest,
          );
      if (!context.mounted) return;
      if (result != null && result.isSuccess) {
        final count = selectedToRequest.length;
        FladderSnack.show(
          'Requested $count ${count == 1 ? 'season' : 'seasons'} on Seerr',
          context: context,
        );
        widget.onSeerrMutated?.call();
        Navigator.of(context).pop();
      } else {
        FladderSnack.show('Could not submit request. Please check Seerr permissions.', context: context);
      }
    } catch (_) {
      if (context.mounted) {
        FladderSnack.show('Could not submit request. Please check your Seerr connection.', context: context);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final seerrCreds = ref.watch(userProvider.select((u) => u?.seerrCredentials));
    final isOffline = ref.watch(offlineStateProvider);
    final seerrAvailable = widget.seerrPoster != null && SeerrHelpers.isConfigured(seerrCreds) && !isOffline;

    final rawReqState = seerrAvailable ? ref.watch(seerrRequestProvider) : null;
    final reqState = (rawReqState != null &&
            rawReqState.poster?.tmdbId == widget.seerrPoster?.tmdbId &&
            rawReqState.poster?.type == SeerrMediaType.tvshow)
        ? rawReqState
        : SeerrRequestModel(poster: widget.seerrPoster);
    final seerrUser = seerrAvailable ? (reqState.currentUser ?? ref.watch(seerrUserProvider)) : null;
    final effectivePoster = seerrAvailable ? (reqState.poster ?? widget.seerrPoster) : null;

    final libByNumber = <int, SeasonModel>{
      for (final s in widget.librarySeasons) s.season: s,
    };
    final seerrSeasons = (effectivePoster?.seasons ?? const <SeerrSeason>[])
        .where((s) => (s.seasonNumber ?? 0) > 0)
        .toList();
    final seerrByNumber = <int, SeerrSeason>{
      for (final s in seerrSeasons)
        if (s.seasonNumber != null) s.seasonNumber!: s,
    };

    final regularNumbers = <int>{...libByNumber.keys, ...seerrByNumber.keys}.where((n) => n > 0).toList()..sort();
    final allNumbers = <int>[
      ...regularNumbers,
      if (libByNumber.containsKey(0)) 0,
    ];

    final seasonStatuses = reqState.seasonStatuses.isNotEmpty
        ? reqState.seasonStatuses
        : (effectivePoster?.seasonStatuses ?? const <int, SeerrMediaStatus>{});

    final libraryCount = libByNumber.keys.where((n) => n > 0).length;
    final missingNumbers = regularNumbers.where((n) {
      if (libByNumber.containsKey(n)) return false;
      final status = seasonStatuses[n];
      return status == null || !status.isKnown || status == SeerrMediaStatus.deleted;
    }).toList();

    final canRequest = seerrAvailable &&
        !_initializing &&
        _initError == null &&
        reqState.hasRequestPermission == true &&
        !reqState.isQuotaRestricted;

    final selectedToRequest = canRequest
        ? ((reqState.selectedSeasonNumbers ?? const <int>[])
            .where((n) => n > 0 && !libByNumber.containsKey(n) && missingNumbers.contains(n))
            .toList()
          ..sort())
        : const <int>[];

    final canManage = effectivePoster != null &&
        effectivePoster.mediaInfo != null &&
        seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.manageRequests) || seerrUser.hasPermission(SeerrPermission.admin));

    final canRequest4k = seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.request4k) || seerrUser.hasPermission(SeerrPermission.request4kTv));
    final hasNon4kServer = reqState.sonarrServers.any((s) => s.is4k != true);
    final canToggle4k = canRequest4k && reqState.has4k && hasNon4kServer;
    final canPickProfile =
        (seerrUser?.canManageRequests ?? false) && (reqState.selectedSonarrServer?.profiles?.isNotEmpty ?? false);
    final showQualityPickerChip = !_initializing && (canToggle4k || canPickProfile);

    final qualityLabel = reqState.selectedProfile?.name ?? (reqState.use4k ? '4K' : '1080p');
    final subtitleParts = <String>[
      widget.seriesTitle,
      '$libraryCount in Library',
      if (missingNumbers.isNotEmpty) '${missingNumbers.length} Missing on Seerr',
    ];

    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.84;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FladderSheetHeader(
              title: effectivePoster != null ? 'Seasons & Requests' : 'Seasons',
              subtitle: subtitleParts.join(' • '),
            ),
            if (effectivePoster != null && (missingNumbers.isNotEmpty || showQualityPickerChip || canManage))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (missingNumbers.isNotEmpty && canRequest) ...[
                        FladderPillChip(
                          label: selectedToRequest.length == missingNumbers.length
                              ? 'Clear Missing'
                              : 'Select All Missing (${missingNumbers.length})',
                          selected: selectedToRequest.length == missingNumbers.length && missingNumbers.isNotEmpty,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          onTap: () {
                            final notifier = ref.read(seerrRequestProvider.notifier);
                            final selectAll = selectedToRequest.length != missingNumbers.length;
                            for (final n in missingNumbers) {
                              notifier.toggleSeason(n, selectAll);
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (showQualityPickerChip) ...[
                        FladderPillChip(
                          label: 'Quality: $qualityLabel',
                          trailingIcon: LucideIcons.chevronDown,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          onTap: () => _showQualityPicker(
                            context,
                            reqState,
                            canToggle4k: canToggle4k,
                            canPickProfile: canPickProfile,
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (canManage)
                        FladderPillChip(
                          label: 'Manage',
                          trailingIcon: LucideIcons.chevronRight,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          onTap: () async {
                            await showMediaManagementSheet(
                              context: context,
                              mediaInfo: effectivePoster,
                              onActionComplete: () {
                                widget.onSeerrMutated?.call();
                                _initializeSeerr();
                              },
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            const Divider(height: 1, color: FladderPalette.borderHairline),
            if (_initializing)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: FladderAdaptiveSpinner(radius: 12),
              )
            else if (_initError != null && seerrAvailable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _initError!,
                        style: AppleHig.metaStyle(color: FladderPalette.textSecondary, size: 12.5),
                      ),
                    ),
                    TextButton(
                      onPressed: _initializeSeerr,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            if (allNumbers.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
                child: Text('No seasons available', style: AppleHig.metaStyle()),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: AppleHig.scrollPhysics(context),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  itemCount: allNumbers.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final number = allNumbers[index];
                    final libSeason = libByNumber[number];
                    final seerrSeason = seerrByNumber[number];
                    final isInLibrary = libSeason != null;
                    final isViewing = widget.activeSeasonNumber == number;
                    final status = seasonStatuses[number];
                    final dlProgress = _seasonDownloadProgress(effectivePoster?.mediaInfo, number);

                    final isDownloading =
                        !isInLibrary && (dlProgress != null || status == SeerrMediaStatus.processing);
                    final isPending = !isInLibrary && !isDownloading && status == SeerrMediaStatus.pending;
                    final isAlreadyTrackedOnSeerr = !isInLibrary &&
                        !isDownloading &&
                        !isPending &&
                        status != null &&
                        status.isKnown &&
                        status != SeerrMediaStatus.deleted;
                    final isSelectable = !isInLibrary &&
                        !isDownloading &&
                        !isPending &&
                        !isAlreadyTrackedOnSeerr &&
                        canRequest &&
                        number > 0;
                    final isSelected = isSelectable && (reqState.selectedSeasons[number] ?? false);

                    final epCount = libSeason?.episodeCount ?? seerrSeason?.episodeCount;
                    final defaultTitle = number == 0 ? 'Specials' : 'Season $number';
                    final title = libSeason?.name.isNotEmpty == true
                        ? libSeason!.name
                        : (seerrSeason?.name?.isNotEmpty == true ? seerrSeason!.name! : defaultTitle);

                    String sub = epCount != null && epCount > 0
                        ? '$epCount ${epCount == 1 ? 'Episode' : 'Episodes'}'
                        : defaultTitle;
                    if (isViewing) {
                      sub = '$sub • Currently viewing';
                    } else if (isDownloading) {
                      sub = dlProgress != null ? '$sub • Downloading ${dlProgress.round()}%' : '$sub • Downloading';
                    } else if (isPending) {
                      sub = '$sub • Pending Approval';
                    } else if (isAlreadyTrackedOnSeerr) {
                      sub = '$sub • Available on Seerr';
                    } else if (!isInLibrary) {
                      sub = '$sub • Not in library';
                    }

                    return Material(
                      color: isViewing ? FladderPalette.accentSoft : FladderPalette.surface2,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          if (isInLibrary) {
                            AppleHig.selectionHaptic();
                            Navigator.of(context).pop(number);
                          } else if (isSelectable) {
                            AppleHig.selectionHaptic();
                            ref.read(seerrRequestProvider.notifier).toggleSeason(number, !isSelected);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isViewing
                                  ? FladderPalette.accent
                                  : isSelected
                                      ? FladderPalette.borderStrong
                                      : FladderPalette.borderHairline,
                              width: isViewing ? 1.2 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: FladderPalette.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      sub,
                                      style: AppleHig.metaStyle(size: 12.5),
                                    ),
                                    if (dlProgress != null) ...[
                                      const SizedBox(height: 6),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(2),
                                        child: SizedBox(
                                          height: 3,
                                          width: 140,
                                          child: LinearProgressIndicator(
                                            value: (dlProgress / 100).clamp(0.0, 1.0),
                                            backgroundColor: const Color(0x28FFFFFF),
                                            valueColor:
                                                const AlwaysStoppedAnimation<Color>(FladderPalette.textPrimary),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              if (isViewing)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.accent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Text(
                                    'Viewing',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: FladderPalette.textPrimary,
                                    ),
                                  ),
                                )
                              else if (isInLibrary)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.surface3,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: FladderPalette.borderHairline),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(LucideIcons.check, size: 13, color: Color(0xFFD4D4D8)),
                                      SizedBox(width: 4),
                                      Text(
                                        'Available',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFFD4D4D8),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else if (isDownloading)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.surface3,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: FladderPalette.borderSubtle),
                                  ),
                                  child: Text(
                                    dlProgress != null ? '${dlProgress.round()}% ↓' : 'Downloading',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: FladderPalette.textPrimary,
                                      fontFeatures: AppleHig.tabularNumbers,
                                    ),
                                  ),
                                )
                              else if (isPending)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.surface3,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: FladderPalette.borderHairline),
                                  ),
                                  child: const Text(
                                    'Pending',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: FladderPalette.textSecondary,
                                    ),
                                  ),
                                )
                              else if (isAlreadyTrackedOnSeerr)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: FladderPalette.surface3,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: FladderPalette.borderHairline),
                                  ),
                                  child: const Text(
                                    'Requested',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: FladderPalette.textSecondary,
                                    ),
                                  ),
                                )
                              else if (isSelectable)
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 140),
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: isSelected ? FladderPalette.accent : Colors.transparent,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isSelected ? FladderPalette.accent : const Color(0xFF52525B),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: isSelected
                                      ? const Icon(LucideIcons.check, size: 15, color: FladderPalette.textPrimary)
                                      : null,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (selectedToRequest.isNotEmpty) ...[
              const Divider(height: 1, color: FladderPalette.borderHairline),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: FladderPalette.textPrimary,
                          foregroundColor: FladderPalette.canvas,
                          elevation: 0,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: (_submitting || _initializing) ? null : () => _submit(context, selectedToRequest),
                        child: _submitting
                            ? const FladderAdaptiveSpinner(radius: 10, color: FladderPalette.canvas)
                            : Text(
                                _ctaLabel(selectedToRequest),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2,
                                ),
                              ),
                      ),
                    ),
                    if (reqState.selectedSonarrServer != null || reqState.selectedRootFolder != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        [
                          reqState.selectedSonarrServer?.name ?? 'Sonarr',
                          if (reqState.selectedProfile?.name != null) reqState.selectedProfile!.name!,
                          if (reqState.selectedRootFolder != null) reqState.selectedRootFolder!,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppleHig.metaStyle(color: FladderPalette.textMuted, size: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _ctaLabel(List<int> numbers) {
    final isContiguous = numbers.length > 1 && numbers.last - numbers.first == numbers.length - 1;
    final preview = numbers.length <= 4
        ? numbers.map((n) => 'S$n').join(', ')
        : isContiguous
            ? 'S${numbers.first}–S${numbers.last}'
            : '${numbers.length} seasons';
    return 'Request ${numbers.length} Selected ${numbers.length == 1 ? 'Season' : 'Seasons'} ($preview)';
  }
}
