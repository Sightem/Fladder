import 'package:material_ui/material_ui.dart';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart' as dto;
import 'package:fladder/models/items/media_streams_model.dart';
import 'package:fladder/models/playback/playback_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';

Future<void> showSubtitleSearchDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _SubtitleSearchDialog(),
  );
}

class _SubtitleSearchDialog extends ConsumerStatefulWidget {
  const _SubtitleSearchDialog();

  @override
  ConsumerState<_SubtitleSearchDialog> createState() => _SubtitleSearchDialogState();
}

class _SubtitleSearchDialogState extends ConsumerState<_SubtitleSearchDialog> {
  static const List<MapEntry<String, String>> _languages = [
    MapEntry('eng', 'English'),
    MapEntry('spa', 'Spanish'),
    MapEntry('fra', 'French'),
    MapEntry('deu', 'German'),
    MapEntry('ita', 'Italian'),
    MapEntry('por', 'Portuguese'),
    MapEntry('jpn', 'Japanese'),
    MapEntry('kor', 'Korean'),
    MapEntry('zho', 'Chinese'),
    MapEntry('ara', 'Arabic'),
    MapEntry('fas', 'Persian'),
    MapEntry('rus', 'Russian'),
    MapEntry('nld', 'Dutch'),
    MapEntry('pol', 'Polish'),
    MapEntry('tur', 'Turkish'),
    MapEntry('swe', 'Swedish'),
    MapEntry('hin', 'Hindi'),
  ];

  late String _selectedLanguage;
  bool _perfectMatchOnly = false;
  bool _searching = false;
  String? _downloadingId;
  String? _error;
  List<dto.RemoteSubtitleInfo> _results = const [];

  @override
  void initState() {
    super.initState();
    final pref = ref.read(userProvider)?.userConfiguration?.subtitleLanguagePreference?.trim().toLowerCase();
    if (pref != null && pref.length == 3 && _languages.any((entry) => entry.key == pref)) {
      _selectedLanguage = pref;
    } else {
      _selectedLanguage = 'eng';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _search();
    });
  }

  Future<void> _search() async {
    final model = ref.read(playBackModel);
    if (model == null) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final response = await ref.read(jellyApiProvider).api.itemsItemIdRemoteSearchSubtitlesLanguageGet(
            itemId: model.item.id,
            language: _selectedLanguage,
            isPerfectMatch: _perfectMatchOnly ? true : null,
          );
      if (!mounted) return;
      if (response.isSuccessful) {
        setState(() {
          _results = response.body ?? const [];
          _searching = false;
        });
      } else {
        setState(() {
          _results = const [];
          _error = 'Search failed (${response.statusCode}). Check server subtitle plugins.';
          _searching = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _results = const [];
        _error = 'Could not search subtitles: $e';
        _searching = false;
      });
    }
  }

  Future<void> _downloadAndApply(dto.RemoteSubtitleInfo info) async {
    final subtitleId = info.id;
    final currentModel = ref.read(playBackModel);
    if (subtitleId == null || subtitleId.isEmpty || currentModel == null) return;

    setState(() => _downloadingId = subtitleId);
    try {
      final api = ref.read(jellyApiProvider).api;
      final existingIds = (currentModel.subStreams ?? const []).map((s) => s.id).toSet();

      final downloadResponse = await api.itemsItemIdRemoteSearchSubtitlesSubtitleIdPost(
        itemId: currentModel.item.id,
        subtitleId: subtitleId,
      );
      if (!mounted) return;

      if (!downloadResponse.isSuccessful) {
        FladderSnack.show('Failed to download subtitle (${downloadResponse.statusCode})', context: context);
        setState(() => _downloadingId = null);
        return;
      }

      // Brief delay for Jellyfin to index the downloaded subtitle file before refreshing playback streams.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;

      final currentPosition = ref.read(mediaPlaybackProvider).position;
      final refreshed = await ref.read(playbackModelHelper).createPlaybackModel(
            context,
            currentModel.item,
            oldModel: currentModel,
            startPosition: currentPosition,
          );
      if (!mounted) return;

      if (refreshed != null) {
        final refreshedSubs = refreshed.subStreams ?? const <SubStreamModel>[];
        final newlyAdded = refreshedSubs
            .where((s) => s.index != SubStreamModel.no().index && !existingIds.contains(s.id))
            .lastOrNull;
        final fallbackExternal = refreshedSubs.where((s) => s.isExternal).lastOrNull;
        final targetSub = newlyAdded ?? fallbackExternal;

        final player = ref.read(videoPlayerProvider);
        if (targetSub != null) {
          final updated = await refreshed.setSubtitle(targetSub, player);
          ref.read(playBackModel.notifier).update((_) => updated ?? refreshed);
          if (updated != null) {
            await ref.read(playbackModelHelper).shouldReload(updated);
          }
        } else {
          ref.read(playBackModel.notifier).update((_) => refreshed);
        }
      }

      if (mounted) {
        FladderSnack.show('Subtitle downloaded and loaded', context: context);
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        FladderSnack.show('Download failed: $e', context: context);
        setState(() => _downloadingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(IconsaxPlusLinear.subtitle),
                      Text('Search Subtitles', style: Theme.of(context).textTheme.titleLarge),
                    ],
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(IconsaxPlusBold.close_circle),
                  ),
                ],
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _selectedLanguage,
                      decoration: const InputDecoration(
                        labelText: 'Language',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _languages
                          .map(
                            (entry) => DropdownMenuItem<String>(
                              value: entry.key,
                              child: Text('${entry.value} (${entry.key})'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() => _selectedLanguage = value);
                        _search();
                      },
                    ),
                  ),
                  FilterChip(
                    label: const Text('Hash match'),
                    selected: _perfectMatchOnly,
                    onSelected: (value) {
                      setState(() => _perfectMatchOnly = value);
                      _search();
                    },
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Search',
                    onPressed: _searching ? null : _search,
                    icon: const Icon(IconsaxPlusLinear.search_normal_1),
                  ),
                ],
              ),
              const Divider(height: 1),
              Expanded(
                child: _searching
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                            ),
                          )
                        : _results.isEmpty
                            ? const Center(child: Text('No remote subtitles found for this language.'))
                            : ListView.separated(
                                itemCount: _results.length,
                                separatorBuilder: (_, _) => const Divider(height: 1),
                                itemBuilder: (context, index) {
                                  final item = _results[index];
                                  final isDownloading = _downloadingId == item.id;
                                  final meta = <String>[
                                    if (item.providerName?.isNotEmpty == true) item.providerName!,
                                    if (item.format?.isNotEmpty == true) item.format!.toUpperCase(),
                                    if (item.downloadCount != null) '${item.downloadCount} dl',
                                    if (item.isHashMatch == true) 'Hash Match',
                                    if (item.hearingImpaired == true) 'HI',
                                    if (item.forced == true) 'Forced',
                                    if (item.aiTranslated == true || item.machineTranslated == true) 'AI/MT',
                                  ];
                                  return ListTile(
                                    dense: true,
                                    title: Text(
                                      item.name ?? 'Unnamed subtitle',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: meta.isNotEmpty ? Text(meta.join(' • ')) : null,
                                    trailing: isDownloading
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : IconButton(
                                            tooltip: 'Download & apply',
                                            onPressed: _downloadingId != null ? null : () => _downloadAndApply(item),
                                            icon: const Icon(IconsaxPlusLinear.document_download),
                                          ),
                                    onTap: _downloadingId != null ? null : () => _downloadAndApply(item),
                                  );
                                },
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
