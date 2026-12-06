import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/seerr/seerr_dashboard_model.dart';
import 'package:fladder/models/seerr/seerr_extended_models.dart';
import 'package:fladder/providers/seerr_extended_provider.dart';
import 'package:fladder/providers/seerr_user_provider.dart';
import 'package:fladder/routes/auto_router.gr.dart';
import 'package:fladder/screens/seerr/widgets/seerr_request_banner_card.dart';
import 'package:fladder/screens/seerr/widgets/seerr_user_label.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/seerr/seerr_models.dart';
import 'package:fladder/theme.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/fladder_image.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/refresh_state.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';
import 'package:fladder/widgets/shared/modal_side_sheet.dart';

Future<void> showSeerrRequestsSheet({
  required BuildContext context,
  required SeerrDashboardPosterModel poster,
  required List<SeerrMediaRequest> requests,
  required Future<void> Function(int requestId) onApprove,
  required Future<void> Function(int requestId) onDecline,
  Future<void> Function(int requestId)? onRetry,
  Future<void> Function(int requestId)? onDelete,
}) async {
  if (AdaptiveLayout.viewSizeOf(context) != ViewSize.phone) {
    await showModalSideSheet(
      context,
      closeButton: true,
      header: Text(context.localized.manageRequest),
      content: _SeerrRequestsSheet(
        poster: poster,
        requests: requests,
        onApprove: onApprove,
        onDecline: onDecline,
        onRetry: onRetry,
        onDelete: onDelete,
      ),
    );
  } else {
    await showBottomSheetPill(
      context: context,
      content: (BuildContext sheetContext, ScrollController scrollController) => _SeerrRequestsSheet(
        poster: poster,
        requests: requests,
        onApprove: onApprove,
        onDecline: onDecline,
        onRetry: onRetry,
        onDelete: onDelete,
        scrollController: scrollController,
      ),
    );
  }
  if (context.mounted) {
    await context.refreshData();
  }
}

Future<bool> showSeerrRequestsDashboardSheet({
  required BuildContext context,
  SeerrRequestFilterTab initialTab = SeerrRequestFilterTab.all,
}) async {
  bool mutated = false;
  void markMutated() {
    mutated = true;
  }

  if (AdaptiveLayout.viewSizeOf(context) != ViewSize.phone) {
    await showModalSideSheet(
      context,
      closeButton: true,
      header: const Text('Seerr Requests'),
      content: _SeerrRequestsDashboardBody(
        initialTab: initialTab,
        onMutated: markMutated,
      ),
    );
  } else {
    await showBottomSheetPill(
      context: context,
      content: (BuildContext sheetContext, ScrollController scrollController) => _SeerrRequestsDashboardBody(
        initialTab: initialTab,
        scrollController: scrollController,
        onMutated: markMutated,
      ),
    );
  }
  return mutated;
}

class _SeerrRequestsSheet extends ConsumerStatefulWidget {
  const _SeerrRequestsSheet({
    required this.poster,
    required this.requests,
    required this.onApprove,
    required this.onDecline,
    this.onRetry,
    this.onDelete,
    this.scrollController,
  });

  final SeerrDashboardPosterModel poster;
  final List<SeerrMediaRequest> requests;
  final Future<void> Function(int requestId) onApprove;
  final Future<void> Function(int requestId) onDecline;
  final Future<void> Function(int requestId)? onRetry;
  final Future<void> Function(int requestId)? onDelete;
  final ScrollController? scrollController;

  @override
  ConsumerState<_SeerrRequestsSheet> createState() => _SeerrRequestsSheetState();
}

class _SeerrRequestsSheetState extends ConsumerState<_SeerrRequestsSheet> {
  final Set<int> _busyIds = <int>{};
  late List<SeerrMediaRequest> _requests;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _requests = List<SeerrMediaRequest>.from(widget.requests);
  }

  @override
  void didUpdateWidget(covariant _SeerrRequestsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requests != widget.requests) {
      _requests = List<SeerrMediaRequest>.from(widget.requests);
    }
  }

  Future<void> _executeAction(
    int requestId,
    Future<void> Function(int requestId) action,
    String successMessage, {
    bool removeFromList = false,
    int? updatedStatus,
  }) async {
    setState(() {
      _busyIds.add(requestId);
      _errorMessage = null;
    });
    try {
      await action(requestId);
      if (!mounted) return;
      FladderSnack.show(successMessage, context: context);
      if (removeFromList) {
        _requests = _requests.where((r) => r.id != requestId).toList();
      } else if (updatedStatus != null) {
        _requests = _requests.map((r) {
          if (r.id != requestId) return r;
          return SeerrMediaRequest(
            id: r.id,
            status: updatedStatus,
            media: r.media,
            createdAt: r.createdAt,
            updatedAt: r.updatedAt,
            requestedBy: r.requestedBy,
            modifiedBy: r.modifiedBy,
            is4k: r.is4k,
            seasons: r.seasons,
            serverId: r.serverId,
            profileId: r.profileId,
            rootFolder: r.rootFolder,
          );
        }).toList();
      }
      if (_requests.isEmpty || widget.requests.length <= 1) {
        Navigator.of(context).pop();
      } else {
        setState(() {});
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
      });
      FladderSnack.show(e.toString(), context: context);
    } finally {
      if (mounted) {
        setState(() {
          _busyIds.remove(requestId);
        });
      }
    }
  }

  Future<void> _confirmAndDelete(int requestId) async {
    final deleteCallback = widget.onDelete;
    if (deleteCallback == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.localized.delete),
        content: Text(context.localized.deleteRequestConfirmation),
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
    await _executeAction(requestId, deleteCallback, 'Request deleted', removeFromList: true);
  }

  @override
  Widget build(BuildContext context) {
    final useParentScroll = widget.scrollController != null;
    final currentSeerrUser = ref.watch(seerrUserProvider);
    final canManageRequests = currentSeerrUser?.canManageRequests ?? false;
    final theme = Theme.of(context);

    return ListView.separated(
      controller: useParentScroll ? widget.scrollController : null,
      physics: useParentScroll ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
      shrinkWrap: useParentScroll,
      padding: const EdgeInsets.all(16),
      itemCount: _requests.length + (_errorMessage != null ? 1 : 0),
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (BuildContext context, int index) {
        var cursor = index;
        if (_errorMessage != null) {
          if (cursor == 0) {
            return _RequestErrorBanner(
              message: _errorMessage!,
              onRetry: () => setState(() => _errorMessage = null),
              retryLabel: context.localized.close,
            );
          }
          cursor -= 1;
        }

        final request = _requests[cursor];
        final requestStatus = SeerrRequestStatus.fromRaw(request.status);
        final requestId = request.id;
        final isPending = requestStatus == SeerrRequestStatus.pending;
        final isFailed = requestStatus == SeerrRequestStatus.failed;
        final myRequest = currentSeerrUser?.id != null && request.requestedBy?.id == currentSeerrUser?.id;
        final isBusy = requestId != null && _busyIds.contains(requestId);
        final canDelete = widget.onDelete != null && (canManageRequests || (myRequest && isPending));

        final requestPoster = widget.poster.copyWith(
          requestStatus: requestStatus,
          requestedBy: request.requestedBy,
          requestedSeasons: request.seasons,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            ExcludeFocus(
              child: IgnorePointer(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 125,
                    maxHeight: 225,
                  ),
                  child: SeerrRequestBannerCard(poster: requestPoster),
                ),
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _RequestBadge(
                  label: requestStatus.isKnown ? requestStatus.label(context) : context.localized.unknown,
                  color: requestStatus.color,
                ),
                if (request.is4k == true)
                  _RequestBadge(
                    label: '4K',
                    color: theme.colorScheme.secondary,
                  ),
                if (request.createdAt != null)
                  _RequestSubPill(label: _formatRelativeDate(request.createdAt!)),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                if (isPending && canManageRequests && requestId != null) ...[
                  ElevatedButton.icon(
                    icon: const Icon(IconsaxPlusBold.close_circle, size: 18),
                    label: Text(context.localized.decline),
                    onPressed: isBusy
                        ? null
                        : () => _executeAction(
                              requestId,
                              widget.onDecline,
                              'Request declined',
                              updatedStatus: 3,
                            ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: theme.colorScheme.errorContainer,
                      foregroundColor: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                  FilledButton.icon(
                    autofocus: cursor == 0 && AdaptiveLayout.inputDeviceOf(context) == InputDevice.dPad,
                    icon: const Icon(IconsaxPlusBold.tick_circle, size: 18),
                    label: Text(context.localized.approve),
                    onPressed: isBusy
                        ? null
                        : () => _executeAction(
                              requestId,
                              widget.onApprove,
                              'Request approved',
                              updatedStatus: 2,
                            ),
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
                if (isFailed && canManageRequests && widget.onRetry != null && requestId != null)
                  FilledButton.tonalIcon(
                    icon: const Icon(IconsaxPlusLinear.refresh_2, size: 18),
                    label: Text(context.localized.retry),
                    onPressed: isBusy
                        ? null
                        : () => _executeAction(
                              requestId,
                              widget.onRetry!,
                              'Request retried',
                              updatedStatus: 2,
                            ),
                  ),
                if (canDelete && requestId != null)
                  OutlinedButton.icon(
                    icon: Icon(IconsaxPlusLinear.trash, size: 18, color: theme.colorScheme.error),
                    label: Text(
                      context.localized.delete,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                    onPressed: isBusy ? null : () => _confirmAndDelete(requestId),
                  ),
                if (isBusy)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SeerrRequestsDashboardBody extends ConsumerWidget {
  final SeerrRequestFilterTab initialTab;
  final ScrollController? scrollController;
  final VoidCallback onMutated;

  const _SeerrRequestsDashboardBody({
    required this.initialTab,
    required this.onMutated,
    this.scrollController,
  });

  String _tabLabel(BuildContext context, SeerrRequestFilterTab tab) {
    return switch (tab) {
      SeerrRequestFilterTab.all => context.localized.all,
      SeerrRequestFilterTab.pending => context.localized.seerrRequestStatusPending,
      SeerrRequestFilterTab.approved => context.localized.seerrRequestStatusApproved,
      SeerrRequestFilterTab.available => context.localized.seerrMediaStatusAvailable,
      SeerrRequestFilterTab.mine => 'Mine',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = seerrRequestsDashboardProvider(initialTab);
    final state = ref.watch(provider);
    final notifier = ref.read(provider.notifier);
    final currentUser = ref.watch(seerrUserProvider);
    final summary = ref.watch(seerrDashboardSummaryProvider);
    final useParentScroll = scrollController != null;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (useParentScroll)
            Row(
              children: [
                const Icon(IconsaxPlusLinear.clock, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Seerr Requests',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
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
                ...SeerrRequestFilterTab.values.map((SeerrRequestFilterTab tab) {
                  final pendingCount = summary.requestCount?.pending ?? 0;
                  final label = (tab == SeerrRequestFilterTab.pending && pendingCount > 0)
                      ? '${_tabLabel(context, tab)} ($pendingCount)'
                      : _tabLabel(context, tab);
                  return ChoiceChip(
                    selected: state.filterTab == tab,
                    label: Text(label),
                    onSelected: (_) => notifier.setFilterTab(tab),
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

    final Widget content;
    if (state.isLoading && state.requests.isEmpty) {
      content = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (state.requests.isEmpty) {
      content = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            if (state.errorMessage != null)
              _RequestErrorBanner(
                message: state.errorMessage!,
                onRetry: notifier.load,
                retryLabel: context.localized.retry,
              ),
            Icon(
              IconsaxPlusLinear.folder_open,
              size: 40,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            Text(
              context.localized.noResults,
              style: Theme.of(context).textTheme.titleMedium,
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
      final itemCount = state.requests.length + (state.hasMore ? 1 : 0) + (state.errorMessage != null ? 1 : 0);
      content = ListView.separated(
        controller: useParentScroll ? scrollController : null,
        shrinkWrap: useParentScroll,
        physics: useParentScroll ? const NeverScrollableScrollPhysics() : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (BuildContext context, int index) {
          var cursor = index;
          if (state.errorMessage != null) {
            if (cursor == 0) {
              return _RequestErrorBanner(
                message: state.errorMessage!,
                onRetry: notifier.load,
                retryLabel: context.localized.retry,
              );
            }
            cursor -= 1;
          }

          if (cursor < state.requests.length) {
            final request = state.requests[cursor];
            final cacheKey = notifier.mediaCacheKey(request.media);
            final poster = cacheKey != null ? state.mediaCache[cacheKey] : null;
            final requestId = request.id;

            return _DashboardRequestCard(
              key: ValueKey<int>(requestId ?? cursor),
              request: request,
              poster: poster,
              currentUser: currentUser,
              isBusy: requestId != null && state.busyRequestIds.contains(requestId),
              onApprove: requestId != null
                  ? () async {
                      await notifier.approveRequest(requestId);
                      onMutated();
                    }
                  : null,
              onDecline: requestId != null
                  ? () async {
                      await notifier.declineRequest(requestId);
                      onMutated();
                    }
                  : null,
              onRetry: requestId != null
                  ? () async {
                      await notifier.retryRequest(requestId);
                      onMutated();
                    }
                  : null,
              onDelete: requestId != null
                  ? () async {
                      await notifier.deleteRequest(requestId);
                      onMutated();
                    }
                  : null,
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
    }

    if (useParentScroll) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          content,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const Divider(height: 1),
        Expanded(child: content),
      ],
    );
  }
}

class _DashboardRequestCard extends StatelessWidget {
  final SeerrMediaRequest request;
  final SeerrDashboardPosterModel? poster;
  final SeerrUserModel? currentUser;
  final bool isBusy;
  final Future<void> Function()? onApprove;
  final Future<void> Function()? onDecline;
  final Future<void> Function()? onRetry;
  final Future<void> Function()? onDelete;

  const _DashboardRequestCard({
    required this.request,
    required this.poster,
    required this.currentUser,
    required this.isBusy,
    this.onApprove,
    this.onDecline,
    this.onRetry,
    this.onDelete,
    super.key,
  });

  bool get _isTv {
    final rawType = request.media?.mediaType?.toLowerCase();
    return rawType == 'tv' || rawType == 'tvshow' || (rawType == null && request.media?.tvdbId != null);
  }

  Future<void> _runWithFeedback(
    BuildContext context,
    Future<void> Function() action,
    String successMessage,
  ) async {
    try {
      await action();
      if (!context.mounted) return;
      FladderSnack.show(successMessage, context: context);
    } catch (e) {
      if (!context.mounted) return;
      FladderSnack.show(e.toString(), context: context);
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    if (onDelete == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.localized.delete),
        content: Text(context.localized.deleteRequestConfirmation),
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
    if (confirmed != true || !context.mounted) return;
    await _runWithFeedback(context, onDelete!, 'Request deleted');
  }

  void _openDetails(BuildContext context) {
    final tmdbId = request.media?.tmdbId;
    if (tmdbId == null) return;
    final router = context.router;
    Navigator.of(context).pop();
    router.push(
      SeerrDetailsRoute(
        mediaType: _isTv ? 'tvshow' : 'movie',
        tmdbId: tmdbId,
        poster: poster,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final requestStatus = request.requestStatus;
    final mediaStatus = SeerrMediaStatus.fromRaw(request.media?.status);
    final isPending = requestStatus == SeerrRequestStatus.pending;
    final isFailed = requestStatus == SeerrRequestStatus.failed;
    final canManageRequests = currentUser?.canManageRequests ?? false;
    final myRequest = currentUser?.id != null && request.requestedBy?.id == currentUser?.id;
    final canDelete = canManageRequests || (myRequest && isPending);

    final tmdbId = request.media?.tmdbId;
    final title = poster?.title ?? (tmdbId != null ? 'Media #$tmdbId' : 'Request #${request.id ?? ''}');
    final seasons = request.seasons ?? const <int>[];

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
                onTap: tmdbId != null ? () => _openDetails(context) : null,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 48,
                    height: 72,
                    child: poster?.images.primary != null
                        ? FladderImage(image: poster!.images.primary, fit: BoxFit.cover)
                        : Container(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Icon(
                              _isTv ? IconsaxPlusLinear.video_horizontal : IconsaxPlusLinear.video,
                              size: 20,
                            ),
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
                      onTap: tmdbId != null ? () => _openDetails(context) : null,
                      child: Text(
                        poster?.releaseYear != null ? '$title (${poster!.releaseYear})' : title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _RequestBadge(
                          label: requestStatus.isKnown ? requestStatus.label(context) : context.localized.unknown,
                          color: requestStatus.color,
                        ),
                        if (mediaStatus.isKnown && mediaStatus != SeerrMediaStatus.pending)
                          _RequestBadge(
                            label: mediaStatus.label(context),
                            color: mediaStatus.color,
                          ),
                        _RequestSubPill(
                          label: _isTv
                              ? context.localized.mediaTypeSeries(1)
                              : context.localized.mediaTypeMovie(1),
                        ),
                        if (request.is4k == true)
                          _RequestBadge(
                            label: '4K',
                            color: theme.colorScheme.secondary,
                          ),
                        if (_isTv && seasons.isNotEmpty)
                          _RequestSubPill(
                            label: '${context.localized.season(seasons.length)}: ${seasons.join(', ')}',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isBusy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          Row(
            children: [
              Expanded(child: SeerrUserLabel(user: request.requestedBy)),
              if (request.createdAt != null)
                Text(
                  _formatRelativeDate(request.createdAt!),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
          if ((canManageRequests && (isPending || isFailed)) || canDelete)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canManageRequests && isPending && onApprove != null)
                  FilledButton.tonalIcon(
                    onPressed: isBusy ? null : () => _runWithFeedback(context, onApprove!, 'Request approved'),
                    icon: const Icon(IconsaxPlusBold.tick_circle, size: 16),
                    label: Text(context.localized.approve),
                  ),
                if (canManageRequests && isPending && onDecline != null)
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : () => _runWithFeedback(context, onDecline!, 'Request declined'),
                    icon: Icon(IconsaxPlusBold.close_circle, size: 16, color: theme.colorScheme.error),
                    label: Text(
                      context.localized.decline,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                if (canManageRequests && isFailed && onRetry != null)
                  FilledButton.tonalIcon(
                    onPressed: isBusy ? null : () => _runWithFeedback(context, onRetry!, 'Request retried'),
                    icon: const Icon(IconsaxPlusLinear.refresh_2, size: 16),
                    label: Text(context.localized.retry),
                  ),
                if (canDelete && onDelete != null)
                  IconButton(
                    tooltip: context.localized.delete,
                    onPressed: isBusy ? null : () => _confirmDelete(context),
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

class _RequestBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _RequestBadge({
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

class _RequestSubPill extends StatelessWidget {
  final String label;

  const _RequestSubPill({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _RequestErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  const _RequestErrorBanner({
    required this.message,
    required this.onRetry,
    required this.retryLabel,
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
              retryLabel,
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRelativeDate(DateTime dateTime) {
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
