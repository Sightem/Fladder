import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/screens/shared/adaptive_dialog.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/filled_button_await.dart';

Future<bool> showSeerrReportIssueDialog({
  required BuildContext context,
  required String title,
  required SeerrMediaType mediaType,
  int? tmdbId,
  int? tvdbId,
  int? seerrMediaId,
  int? initialSeason,
  int? initialEpisode,
  List<int>? availableSeasons,
}) async {
  bool reported = false;
  await showDialogAdaptive(
    context: context,
    builder: (BuildContext dialogContext) => SeerrReportIssueDialog(
      title: title,
      mediaType: mediaType,
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      seerrMediaId: seerrMediaId,
      initialSeason: initialSeason,
      initialEpisode: initialEpisode,
      availableSeasons: availableSeasons,
      onReported: () {
        reported = true;
      },
    ),
  );
  return reported;
}

class SeerrReportIssueDialog extends ConsumerStatefulWidget {
  final String title;
  final SeerrMediaType mediaType;
  final int? tmdbId;
  final int? tvdbId;
  final int? seerrMediaId;
  final int? initialSeason;
  final int? initialEpisode;
  final List<int>? availableSeasons;
  final VoidCallback? onReported;

  const SeerrReportIssueDialog({
    required this.title,
    required this.mediaType,
    this.tmdbId,
    this.tvdbId,
    this.seerrMediaId,
    this.initialSeason,
    this.initialEpisode,
    this.availableSeasons,
    this.onReported,
    super.key,
  });

  @override
  ConsumerState<SeerrReportIssueDialog> createState() => _SeerrReportIssueDialogState();
}

class _SeerrReportIssueDialogState extends ConsumerState<SeerrReportIssueDialog> {
  late final TextEditingController _messageController;
  late final TextEditingController _seasonController;
  late final TextEditingController _episodeController;

  SeerrIssueType _issueType = SeerrIssueType.video;
  int? _resolvedMediaId;
  List<int> _seasons = const <int>[];
  late int _selectedSeason;
  bool _resolvingMedia = false;
  String? _resolveError;
  String? _submitError;
  String? _messageError;

  bool get _isTv => widget.mediaType == SeerrMediaType.tvshow;

  @override
  void initState() {
    super.initState();
    _selectedSeason = (widget.initialSeason != null && widget.initialSeason! > 0) ? widget.initialSeason! : 0;
    final initialEpisode = (widget.initialEpisode != null && widget.initialEpisode! > 0) ? widget.initialEpisode! : 0;
    _seasons = (widget.availableSeasons ?? const <int>[])
        .where((int season) => season > 0)
        .toSet()
        .toList()
      ..sort();
    _resolvedMediaId = widget.seerrMediaId;

    _messageController = TextEditingController();
    _seasonController = TextEditingController(text: _selectedSeason > 0 ? _selectedSeason.toString() : '');
    _episodeController = TextEditingController(text: initialEpisode > 0 ? initialEpisode.toString() : '');

    if (_resolvedMediaId == null || (_isTv && _seasons.isEmpty)) {
      Future<void>.microtask(_resolveMedia);
    }
  }

  @override
  void dispose() {
    _messageController.dispose();
    _seasonController.dispose();
    _episodeController.dispose();
    super.dispose();
  }

  Future<void> _resolveMedia() async {
    if (!mounted) return;
    setState(() {
      _resolvingMedia = true;
      _resolveError = null;
    });

    try {
      final api = ref.read(seerrExtendedApiProvider);
      int? targetTmdbId = widget.tmdbId;

      if (targetTmdbId == null && widget.title.trim().isNotEmpty) {
        final searchResp = await api.searchMedia(widget.title.trim());
        final results = searchResp?.results ?? const <SeerrDiscoverItem>[];
        for (final item in results) {
          if (item.mediaType != widget.mediaType) continue;
          if (widget.tvdbId != null && item.mediaInfo?.tvdbId == widget.tvdbId) {
            targetTmdbId = item.id ?? item.mediaInfo?.tmdbId;
            break;
          }
          targetTmdbId ??= item.id ?? item.mediaInfo?.tmdbId;
        }
      }

      if (targetTmdbId == null) {
        if (!mounted) return;
        setState(() {
          _resolvingMedia = false;
          _resolveError = 'No TMDB match was found in Seerr for "${widget.title}".';
        });
        return;
      }

      if (_isTv) {
        final tvDetails = await api.getTvDetails(targetTmdbId);
        if (!mounted) return;
        final resolvedSeasons = (tvDetails?.seasons ?? const <SeerrSeason>[])
            .map((SeerrSeason season) => season.seasonNumber)
            .whereType<int>()
            .where((int season) => season > 0)
            .toSet()
            .toList()
          ..sort();
        setState(() {
          _resolvedMediaId = _resolvedMediaId ?? tvDetails?.mediaInfo?.id;
          if (resolvedSeasons.isNotEmpty) {
            _seasons = resolvedSeasons;
          }
          _resolvingMedia = false;
          if (_resolvedMediaId == null) {
            _resolveError = 'This series is not yet indexed in Seerr. Request it or scan your library in Seerr first.';
          }
        });
      } else {
        final movieDetails = await api.getMovieDetails(targetTmdbId);
        if (!mounted) return;
        setState(() {
          _resolvedMediaId = _resolvedMediaId ?? movieDetails?.mediaInfo?.id;
          _resolvingMedia = false;
          if (_resolvedMediaId == null) {
            _resolveError = 'This movie is not yet indexed in Seerr. Request it or scan your library in Seerr first.';
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _resolvingMedia = false;
        _resolveError = e.toString();
      });
    }
  }

  Future<void> _submit() async {
    final description = _messageController.text.trim();
    if (description.isEmpty) {
      setState(() {
        _messageError = 'Please enter a description of the issue.';
      });
      return;
    }

    final mediaId = _resolvedMediaId;
    if (mediaId == null) {
      setState(() {
        _submitError = _resolveError ?? 'Unable to resolve Seerr media record.';
      });
      return;
    }

    final season = _isTv ? (int.tryParse(_seasonController.text.trim()) ?? _selectedSeason) : 0;
    final episode = (_isTv && season > 0) ? (int.tryParse(_episodeController.text.trim()) ?? 0) : 0;

    setState(() {
      _messageError = null;
      _submitError = null;
    });

    try {
      final api = ref.read(seerrExtendedApiProvider);
      await api.createIssue(
        mediaId: mediaId,
        issueType: _issueType,
        message: description,
        problemSeason: season < 0 ? 0 : season,
        problemEpisode: episode < 0 ? 0 : episode,
      );
      if (!mounted) return;
      await ref.read(seerrDashboardSummaryProvider.notifier).refresh();
      if (!mounted) return;
      FladderSnack.show('Issue reported to Seerr', context: context);
      widget.onReported?.call();
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSubmit = !_resolvingMedia && _resolvedMediaId != null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 520,
        maxHeight: MediaQuery.sizeOf(context).height * 0.88,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Row(
              children: [
                const Icon(IconsaxPlusLinear.warning_2),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Report Issue',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(IconsaxPlusBold.close_circle),
                ),
              ],
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 14,
                  children: [
                    if (_resolvingMedia)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                          borderRadius: FladderTheme.smallShape.borderRadius,
                        ),
                        child: const Row(
                          spacing: 12,
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            Expanded(child: Text('Looking up media in Seerr...')),
                          ],
                        ),
                      ),
                    if (_resolveError != null && _resolvedMediaId == null)
                      _ErrorNotice(
                        message: _resolveError!,
                        actionLabel: context.localized.retry,
                        onAction: _resolveMedia,
                      ),
                    if (_submitError != null) _ErrorNotice(message: _submitError!),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        Text(
                          'Issue Type',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: SeerrIssueType.values.map((SeerrIssueType type) {
                            final selected = _issueType == type;
                            return ChoiceChip(
                              selected: selected,
                              avatar: Icon(type.icon, size: 18),
                              label: Text(type.label),
                              onSelected: (_) {
                                setState(() => _issueType = type);
                              },
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                    if (_isTv) _buildEpisodeScopeSection(context),
                    OutlinedTextField(
                      controller: _messageController,
                      label: 'Description',
                      placeHolder: 'Describe the video, audio, subtitle, or playback problem...',
                      maxLines: 4,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      errorText: _messageError,
                      onChanged: (_) {
                        if (_messageError != null) {
                          setState(() => _messageError = null);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(context.localized.cancel),
                ),
                FilledButtonAwait(
                  onPressed: canSubmit ? _submit : null,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      Icon(IconsaxPlusBold.send_2, size: 18),
                      Text('Submit Issue'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEpisodeScopeSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          'Affected Scope (optional)',
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        if (_seasons.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                selected: _selectedSeason == 0,
                label: Text(context.localized.all),
                onSelected: (_) {
                  setState(() {
                    _selectedSeason = 0;
                    _seasonController.text = '';
                    _episodeController.text = '';
                  });
                },
              ),
              ..._seasons.map((int season) {
                return ChoiceChip(
                  selected: _selectedSeason == season,
                  label: Text('S$season'),
                  onSelected: (_) {
                    setState(() {
                      _selectedSeason = season;
                      _seasonController.text = season.toString();
                    });
                  },
                );
              }),
            ],
          ),
        Row(
          spacing: 12,
          children: [
            if (_seasons.isEmpty)
              Expanded(
                child: OutlinedTextField(
                  controller: _seasonController,
                  label: '${context.localized.season(1)} (optional)',
                  placeHolder: '0 = All',
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                  onChanged: (String value) {
                    final parsed = int.tryParse(value.trim()) ?? 0;
                    setState(() {
                      _selectedSeason = parsed;
                      if (parsed <= 0) {
                        _episodeController.text = '';
                      }
                    });
                  },
                ),
              ),
            Expanded(
              child: OutlinedTextField(
                controller: _episodeController,
                label: '${context.localized.episode(1)} (optional)',
                placeHolder: _selectedSeason > 0 ? 'All in S$_selectedSeason' : 'Select a season first',
                enabled: _selectedSeason > 0,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _ErrorNotice({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: FladderTheme.smallShape.borderRadius,
      ),
      child: Row(
        spacing: 10,
        children: [
          Icon(IconsaxPlusLinear.danger, color: theme.colorScheme.onErrorContainer),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onErrorContainer),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Text(
                actionLabel!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
        ],
      ),
    );
  }
}
