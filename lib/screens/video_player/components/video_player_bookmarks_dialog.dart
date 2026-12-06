import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/items/episode_model.dart';
import 'package:fladder/models/settings/video_player_settings.dart';
import 'package:fladder/providers/video_bookmarks_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/theme/fladder_design_tokens.dart';
import 'package:fladder/util/duration_extensions.dart';

Future<void> showVideoBookmarksDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const FladderDarkScope(child: _VideoBookmarksDialog()),
  );
}

class _VideoBookmarksDialog extends ConsumerStatefulWidget {
  const _VideoBookmarksDialog();

  @override
  ConsumerState<_VideoBookmarksDialog> createState() => _VideoBookmarksDialogState();
}

class _VideoBookmarksDialogState extends ConsumerState<_VideoBookmarksDialog> {
  final TextEditingController _labelController = TextEditingController();
  late Duration _bookmarkPosition;

  @override
  void initState() {
    super.initState();
    _bookmarkPosition = ref.read(mediaPlaybackProvider).position;
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(playBackModel.select((value) => value?.item));
    final livePosition = ref.watch(mediaPlaybackProvider.select((value) => value.position));
    final isLibMpv = ref.watch(videoPlayerProvider.select((value) => value.backend)) == PlayerOptions.libMPV;
    final abLoop = ref.watch(abLoopProvider);
    final bookmarks = ref.watch(videoBookmarksProvider)[item?.id] ?? const <VideoBookmark>[];

    final mediaQuery = MediaQuery.of(context);
    final availableHeight = (mediaQuery.size.height - mediaQuery.viewInsets.bottom - 48).clamp(200.0, 540.0);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: availableHeight),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                children: [
                  const Icon(IconsaxPlusLinear.bookmark),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bookmarks & A-B Loop',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(IconsaxPlusBold.close_circle),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (isLibMpv) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('A-B Loop', style: Theme.of(context).textTheme.titleSmall),
                                  Flexible(
                                    child: Text(
                                      'A: ${abLoop.pointA?.readAbleDuration ?? '--'}  •  B: ${abLoop.pointB?.readAbleDuration ?? '--'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () => ref.read(abLoopProvider.notifier).setPointA(livePosition),
                                    child: Text('Set A (${livePosition.readAbleDuration})'),
                                  ),
                                  FilledButton.tonal(
                                    onPressed: () => ref.read(abLoopProvider.notifier).setPointB(livePosition),
                                    child: Text('Set B (${livePosition.readAbleDuration})'),
                                  ),
                                  if (abLoop.hasAnyPoint)
                                    OutlinedButton(
                                      onPressed: () => ref.read(abLoopProvider.notifier).clear(),
                                      child: const Text('Clear'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                      if (item != null)
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _labelController,
                                decoration: InputDecoration(
                                  hintText: 'Note at ${_bookmarkPosition.readAbleDuration} (optional)',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () {
                                final String title =
                                    item is EpisodeModel ? (item.seriesName ?? item.name) : item.name;
                                final String? sub =
                                    item is EpisodeModel ? 'S${item.season}:E${item.episode}' : null;
                                final String? img = item.images?.backDrop?.firstOrNull?.path ??
                                    item.images?.primary?.path ??
                                    item.bannerImage?.path;
                                ref.read(videoBookmarksProvider.notifier).addBookmark(
                                      item.id,
                                      _bookmarkPosition,
                                      label: _labelController.text,
                                      itemTitle: title,
                                      subtitle: sub,
                                      imageUrl: img,
                                    );
                                _labelController.clear();
                                setState(() {
                                  _bookmarkPosition = ref.read(mediaPlaybackProvider).position;
                                });
                              },
                              icon: const Icon(IconsaxPlusLinear.bookmark_2, size: 18),
                              label: const Text('Save'),
                            ),
                          ],
                        ),
                      if (bookmarks.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(child: Text('No bookmarks saved for this video yet.')),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: bookmarks.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final bm = bookmarks[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(IconsaxPlusLinear.bookmark),
                              title: Text(bm.label.isEmpty ? bm.position.readAbleDuration : bm.label),
                              subtitle: bm.label.isEmpty ? null : Text(bm.position.readAbleDuration),
                              trailing: IconButton(
                                tooltip: 'Delete bookmark',
                                onPressed: item == null
                                    ? null
                                    : () => ref.read(videoBookmarksProvider.notifier).removeBookmark(item.id, bm.id),
                                icon: const Icon(IconsaxPlusLinear.trash, size: 18),
                              ),
                              onTap: () {
                                ref.read(videoPlayerProvider).seek(bm.position);
                                Navigator.of(context).pop();
                              },
                            );
                          },
                        ),
                    ],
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
