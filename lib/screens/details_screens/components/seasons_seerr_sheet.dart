import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fladder/models/items/season_model.dart';
import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/providers/seerr/seerr_request_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/screens/seerr/seerr_media_management.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';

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
    builder: (sheetContext) => _SeasonsSeerrSheetContent(
      seriesTitle: seriesTitle,
      librarySeasons: librarySeasons,
      activeSeasonNumber: activeSeasonNumber,
      seerrPoster: seerrPoster,
      onSeerrMutated: onSeerrMutated,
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

  @override
  void initState() {
    super.initState();
    if (widget.seerrPoster != null) {
      _initializing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await ref.read(seerrRequestProvider.notifier).initialize(widget.seerrPoster!);
        if (mounted) {
          setState(() => _initializing = false);
        }
      });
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

  Future<void> _showQualityPicker(BuildContext context, SeerrRequestModel reqState) async {
    final notifier = ref.read(seerrRequestProvider.notifier);
    final profiles = reqState.selectedSonarrServer?.profiles ?? const <SeerrServiceProfile>[];
    if (!reqState.has4k && profiles.isEmpty) return;

    AppleHig.selectionHaptic();
    if (AppleHig.isApplePlatform(context)) {
      await showCupertinoModalPopup<void>(
        context: context,
        builder: (popupContext) => CupertinoActionSheet(
          title: const Text('Quality & Profile'),
          actions: [
            if (reqState.has4k)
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
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: FladderPalette.surface1,
      builder: (popupContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            if (reqState.has4k)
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
    );
  }

  Future<void> _submit(BuildContext context, SeerrRequestModel reqState) async {
    final selectedSeasons = reqState.selectedSeasonNumbers ?? const <int>[];
    if (_submitting || selectedSeasons.isEmpty) return;
    setState(() => _submitting = true);
    AppleHig.mediumHaptic();
    try {
      final result = await ref.read(seerrRequestProvider.notifier).submitRequest();
      if (!context.mounted) return;
      if (result != null && result.isSuccess) {
        final count = selectedSeasons.length;
        FladderSnack.show(
          'Requested $count ${count == 1 ? 'season' : 'seasons'} on Seerr',
          context: context,
        );
        widget.onSeerrMutated?.call();
        Navigator.of(context).pop();
      } else {
        FladderSnack.show('Could not submit request. Please check Seerr permissions.', context: context);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reqState = ref.watch(seerrRequestProvider);
    final seerrUser = ref.watch(seerrUserProvider);
    final effectivePoster = reqState.poster ?? widget.seerrPoster;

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

    final allNumbers = <int>{...libByNumber.keys, ...seerrByNumber.keys}.where((n) => n > 0).toList()..sort();

    final seasonStatuses = reqState.seasonStatuses.isNotEmpty
        ? reqState.seasonStatuses
        : (effectivePoster?.seasonStatuses ?? const <int, SeerrMediaStatus>{});

    final libraryCount = libByNumber.keys.where((n) => n > 0).length;
    final missingNumbers = allNumbers.where((n) {
      if (libByNumber.containsKey(n)) return false;
      final status = seasonStatuses[n];
      return status == null || !status.isKnown || status == SeerrMediaStatus.deleted;
    }).toList();

    final selectedToRequest = (reqState.selectedSeasonNumbers ?? const <int>[])
        .where((n) => !libByNumber.containsKey(n))
        .toList()
      ..sort();

    final canManage = effectivePoster != null &&
        seerrUser != null &&
        (seerrUser.hasPermission(SeerrPermission.manageRequests) || seerrUser.hasPermission(SeerrPermission.admin));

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
            if (effectivePoster != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      if (missingNumbers.isNotEmpty) ...[
                        FladderPillChip(
                          label: selectedToRequest.length == missingNumbers.length
                              ? 'Clear Missing'
                              : 'Select All Missing (${missingNumbers.length})',
                          selected: selectedToRequest.length == missingNumbers.length && missingNumbers.isNotEmpty,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          onTap: () {
                            final notifier = ref.read(seerrRequestProvider.notifier);
                            if (selectedToRequest.length == missingNumbers.length) {
                              for (final n in missingNumbers) {
                                notifier.toggleSeason(n, false);
                              }
                            } else {
                              notifier.selectAllSeasons();
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (reqState.selectedSonarrServer != null || reqState.has4k) ...[
                        FladderPillChip(
                          label: 'Quality: $qualityLabel',
                          trailingIcon: LucideIcons.chevronDown,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          onTap: () => _showQualityPicker(context, reqState),
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (canManage)
                        FladderPillChip(
                          label: 'Manage',
                          trailingIcon: LucideIcons.chevronRight,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          onTap: () async {
                            await showMediaManagementSheet(
                              context: context,
                              mediaInfo: effectivePoster,
                              onActionComplete: () => widget.onSeerrMutated?.call(),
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
                padding: EdgeInsets.symmetric(vertical: 20),
                child: FladderAdaptiveSpinner(radius: 12),
              ),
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
                  final isSelectable = !isInLibrary && !isDownloading && !isPending && effectivePoster != null;
                  final isSelected = isSelectable && (reqState.selectedSeasons[number] ?? false);

                  final epCount = libSeason?.episodeCount ?? seerrSeason?.episodeCount;
                  final title = libSeason?.name.isNotEmpty == true
                      ? libSeason!.name
                      : (seerrSeason?.name?.isNotEmpty == true ? seerrSeason!.name! : 'Season $number');

                  String sub = epCount != null && epCount > 0 ? '$epCount Episodes' : 'Season $number';
                  if (isViewing) {
                    sub = '$sub • Currently viewing';
                  } else if (isDownloading) {
                    sub = dlProgress != null ? '$sub • Downloading ${dlProgress.round()}%' : '$sub • Downloading';
                  } else if (isPending) {
                    sub = '$sub • Pending Approval';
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
                                          valueColor: const AlwaysStoppedAnimation<Color>(FladderPalette.textPrimary),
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
                        onPressed: _submitting ? null : () => _submit(context, reqState),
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
    final preview =
        numbers.length <= 4 ? numbers.map((n) => 'S$n').join(', ') : 'S${numbers.first}–S${numbers.last}';
    return 'Request ${numbers.length} Selected ${numbers.length == 1 ? 'Season' : 'Seasons'} ($preview)';
  }
}
