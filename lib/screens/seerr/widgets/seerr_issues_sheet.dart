import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/seerr/widgets/seerr_user_label.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';
import 'package:fladder/widgets/shared/modal_side_sheet.dart';

Future<void> showSeerrIssuesSheet({
  required BuildContext context,
  int? filterMediaId,
  int? filterTmdbId,
  SeerrMediaType? filterMediaType,
  String? filterTitle,
}) async {
  final scope = SeerrIssuesScope(
    mediaId: filterMediaId,
    tmdbId: filterTmdbId,
    mediaType: filterMediaType,
  );
  final headerTitle = filterTitle != null && filterTitle.isNotEmpty ? 'Issues • $filterTitle' : 'Seerr Issues';

  if (AdaptiveLayout.viewSizeOf(context) != ViewSize.phone) {
    await showModalSideSheet(
      context,
      closeButton: true,
      header: Text(
        headerTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      content: _SeerrIssuesSheetBody(scope: scope, filterTitle: filterTitle),
    );
  } else {
    await showBottomSheetPill(
      context: context,
      content: (BuildContext sheetContext, ScrollController scrollController) => _SeerrIssuesSheetBody(
        scope: scope,
        filterTitle: filterTitle,
        scrollController: scrollController,
      ),
    );
  }
}

class _SeerrIssuesSheetBody extends ConsumerWidget {
  final SeerrIssuesScope scope;
  final String? filterTitle;
  final ScrollController? scrollController;

  const _SeerrIssuesSheetBody({
    required this.scope,
    this.filterTitle,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = seerrIssuesStateProvider(scope);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    final currentUser = ref.watch(seerrUserProvider);
    final visibleIssues = notifier.filteredIssues();
    final useParentScroll = scrollController != null;

    final filterHeader = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (useParentScroll)
            Row(
              children: [
                const Icon(IconsaxPlusLinear.warning_2, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    filterTitle != null && filterTitle!.isNotEmpty ? 'Issues • $filterTitle' : 'Seerr Issues',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: context.localized.refresh,
                  onPressed: state.isLoading ? null : notifier.load,
                  icon: const Icon(IconsaxPlusLinear.refresh),
                ),
              ],
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                if (scope.hasMediaFilter)
                  FilterChip(
                    selected: !state.showAllMedia,
                    label: Text(state.showAllMedia ? 'All media' : 'This title'),
                    onSelected: (_) => notifier.toggleShowAllMedia(),
                  ),
                ...SeerrIssueFilter.values.map((SeerrIssueFilter filter) {
                  return ChoiceChip(
                    selected: state.filter == filter,
                    label: Text(filter.label),
                    onSelected: (_) => notifier.setFilter(filter),
                  );
                }),
                if (!useParentScroll)
                  IconButton(
                    tooltip: context.localized.refresh,
                    onPressed: state.isLoading ? null : notifier.load,
                    icon: const Icon(IconsaxPlusLinear.refresh),
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final Widget bodyContent;
    if (state.isLoading && state.issues.isEmpty) {
      bodyContent = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (visibleIssues.isEmpty) {
      bodyContent = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            if (state.errorMessage != null) _IssueErrorBanner(message: state.errorMessage!, onRetry: notifier.load),
            Icon(
              IconsaxPlusLinear.tick_circle,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            Text(
              state.filter == SeerrIssueFilter.open ? 'No open issues' : 'No issues found',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (state.hasMore)
              state.isLoadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: CircularProgressIndicator(),
                    )
                  : FilledButton.tonal(
                      onPressed: notifier.loadMore,
                      child: const Text('Load more'),
                    ),
            OutlinedButton.icon(
              onPressed: notifier.load,
              icon: const Icon(IconsaxPlusLinear.refresh),
              label: Text(context.localized.refresh),
            ),
          ],
        ),
      );
    } else {
      final itemCount = visibleIssues.length + (state.hasMore ? 1 : 0) + (state.errorMessage != null ? 1 : 0);
      final listView = ListView.separated(
        controller: useParentScroll ? scrollController : null,
        shrinkWrap: useParentScroll,
        physics: useParentScroll ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (BuildContext context, int index) {
          var cursor = index;
          if (state.errorMessage != null) {
            if (cursor == 0) {
              return _IssueErrorBanner(message: state.errorMessage!, onRetry: notifier.load);
            }
            cursor -= 1;
          }

          if (cursor < visibleIssues.length) {
            final issue = visibleIssues[cursor];
            final cacheKey = notifier.mediaCacheKey(issue.media);
            final poster = cacheKey != null ? state.mediaCache[cacheKey] : null;
            return _SeerrIssueCard(
              key: ValueKey<int>(issue.id),
              issue: issue,
              poster: poster,
              currentUser: currentUser,
              isBusy: state.busyIssueIds.contains(issue.id),
              onAddComment: (String message) => notifier.addComment(issue.id, message),
              onUpdateStatus: (SeerrIssueStatus status) => notifier.updateStatus(issue.id, status),
              onDelete: () => notifier.deleteIssue(issue.id),
            );
          }

          return Center(
            child: state.isLoadingMore
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(),
                  )
                : OutlinedButton(
                    onPressed: notifier.loadMore,
                    child: const Text('Load more'),
                  ),
          );
        },
      );

      bodyContent = listView;
    }

    if (useParentScroll) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          filterHeader,
          bodyContent,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        filterHeader,
        const Divider(height: 1),
        Expanded(child: bodyContent),
      ],
    );
  }
}

class _SeerrIssueCard extends StatefulWidget {
  final SeerrIssue issue;
  final SeerrDashboardPosterModel? poster;
  final SeerrUserModel? currentUser;
  final bool isBusy;
  final Future<SeerrIssue?> Function(String message) onAddComment;
  final Future<SeerrIssue> Function(SeerrIssueStatus status) onUpdateStatus;
  final Future<void> Function() onDelete;

  const _SeerrIssueCard({
    required this.issue,
    required this.poster,
    required this.currentUser,
    required this.isBusy,
    required this.onAddComment,
    required this.onUpdateStatus,
    required this.onDelete,
    super.key,
  });

  @override
  State<_SeerrIssueCard> createState() => _SeerrIssueCardState();
}

class _SeerrIssueCardState extends State<_SeerrIssueCard> {
  bool _showCommentBox = false;
  late final TextEditingController _commentController;

  @override
  void initState() {
    super.initState();
    _commentController = TextEditingController();
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  bool get _canManageIssues => widget.currentUser?.hasPermission(SeerrPermission.manageIssues) ?? false;

  bool get _isOwner =>
      widget.currentUser?.id != null && widget.issue.createdBy?.id == widget.currentUser?.id;

  bool get _canComment =>
      _canManageIssues || _isOwner || (widget.currentUser?.hasPermission(SeerrPermission.createIssues) ?? false);

  bool get _canResolveOrReopen => _canManageIssues || _isOwner;

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty) return;

    try {
      await widget.onAddComment(text);
      if (!mounted) return;
      _commentController.clear();
      setState(() => _showCommentBox = false);
      FladderSnack.show('Comment added', context: context);
    } catch (e) {
      if (!mounted) return;
      FladderSnack.show('Failed to add comment: $e', context: context);
    }
  }

  Future<void> _toggleStatus() async {
    final targetStatus = widget.issue.isOpen ? SeerrIssueStatus.resolved : SeerrIssueStatus.open;
    try {
      await widget.onUpdateStatus(targetStatus);
      if (!mounted) return;
      FladderSnack.show(
        targetStatus == SeerrIssueStatus.resolved ? 'Issue marked as resolved' : 'Issue reopened',
        context: context,
      );
    } catch (e) {
      if (!mounted) return;
      FladderSnack.show('Failed to update issue: $e', context: context);
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.localized.delete),
        content: const Text('Delete this issue permanently?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.localized.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.localized.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await widget.onDelete();
      if (!mounted) return;
      FladderSnack.show('Issue deleted', context: context);
    } catch (e) {
      if (!mounted) return;
      FladderSnack.show('Failed to delete issue: $e', context: context);
    }
  }

  void _openDetails() {
    final tmdbId = widget.issue.media?.tmdbId;
    if (tmdbId == null) return;
    final rawType = widget.issue.media?.mediaType?.toLowerCase();
    final isTv = rawType == 'tv' || rawType == 'tvshow' || (rawType == null && widget.issue.media?.tvdbId != null);
    final router = context.router;
    Navigator.of(context).pop();
    router.push(
      SeerrDetailsRoute(
        mediaType: isTv ? 'tvshow' : 'movie',
        tmdbId: tmdbId,
        poster: widget.poster,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final issue = widget.issue;
    final poster = widget.poster;
    final tmdbId = issue.media?.tmdbId;
    final mediaTitle = poster?.title ?? (tmdbId != null ? 'Media #$tmdbId' : 'Issue #${issue.id}');
    final scopeLabel = issue.episodeScopeLabel;

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh.withValues(alpha: 0.6),
        borderRadius: FladderTheme.smallShape.borderRadius,
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              GestureDetector(
                onTap: tmdbId != null ? _openDetails : null,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 44,
                    height: 66,
                    child: poster?.images.primary != null
                        ? FladderImage(image: poster!.images.primary, fit: BoxFit.cover)
                        : Container(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Icon(issue.issueType.icon, size: 20),
                          ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    GestureDetector(
                      onTap: tmdbId != null ? _openDetails : null,
                      child: Text(
                        poster?.releaseYear != null ? '$mediaTitle (${poster!.releaseYear})' : mediaTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _StatusBadge(
                          label: issue.status.label,
                          color: issue.status.color,
                        ),
                        _ChipPill(
                          icon: issue.issueType.icon,
                          label: issue.issueType.label,
                        ),
                        if (scopeLabel != null)
                          _ChipPill(
                            label: scopeLabel,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.isBusy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(child: SeerrUserLabel(user: issue.createdBy)),
              if (issue.createdAt != null)
                Text(
                  _formatRelativeTime(issue.createdAt!),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
          if (issue.comments.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainer.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: issue.comments.map((SeerrIssueComment comment) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              comment.user?.label ?? issue.createdBy?.label ?? context.localized.unknown,
                              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (comment.createdAt != null)
                            Text(
                              _formatRelativeTime(comment.createdAt!),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                      SelectableText(
                        comment.message,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          if (_showCommentBox)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 8,
              children: [
                Expanded(
                  child: OutlinedTextField(
                    controller: _commentController,
                    label: 'Add comment',
                    placeHolder: 'Write a comment...',
                    maxLines: 2,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submitComment(),
                  ),
                ),
                IconButton.filled(
                  onPressed: widget.isBusy ? null : _submitComment,
                  icon: const Icon(IconsaxPlusBold.send_2, size: 18),
                ),
              ],
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (_canComment)
                OutlinedButton.icon(
                  onPressed: widget.isBusy ? null : () => setState(() => _showCommentBox = !_showCommentBox),
                  icon: const Icon(IconsaxPlusLinear.edit_2, size: 16),
                  label: Text(_showCommentBox ? context.localized.cancel : 'Comment'),
                ),
              if (_canResolveOrReopen)
                FilledButton.tonalIcon(
                  onPressed: widget.isBusy ? null : _toggleStatus,
                  icon: Icon(
                    issue.isOpen ? IconsaxPlusBold.tick_circle : IconsaxPlusLinear.refresh_2,
                    size: 16,
                  ),
                  label: Text(issue.isOpen ? 'Resolve' : 'Reopen'),
                ),
              if (_canManageIssues)
                IconButton(
                  tooltip: context.localized.delete,
                  onPressed: widget.isBusy ? null : _confirmDelete,
                  icon: Icon(
                    IconsaxPlusLinear.trash,
                    color: theme.colorScheme.error,
                    size: 18,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _StatusBadge({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(210),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }
}

class _ChipPill extends StatelessWidget {
  final IconData? icon;
  final String label;

  const _ChipPill({
    this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (icon != null) Icon(icon, size: 13),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _IssueErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _IssueErrorBanner({
    required this.message,
    required this.onRetry,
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
          TextButton(
            onPressed: onRetry,
            child: Text(
              context.localized.retry,
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRelativeTime(DateTime dateTime) {
  final local = dateTime.toLocal();
  final diff = DateTime.now().difference(local);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return '${diff.inMinutes}m ago';
  if (diff.inDays < 1) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}
