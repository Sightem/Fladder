import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/settings/client_settings_provider.dart';
import 'package:fladder/providers/settings/smart_sync_settings_provider.dart';
import 'package:fladder/providers/sync/background_download_provider.dart';
import 'package:fladder/providers/sync_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/screens/settings/widgets/transcode_music_settings_popup.dart';
import 'package:fladder/screens/settings/widgets/transcode_settings_popup.dart';
import 'package:fladder/screens/shared/default_alert_dialog.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/input_fields.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/size_formatting.dart';
import 'package:fladder/widgets/shared/item_actions.dart';

List<Widget> buildClientSettingsDownload(BuildContext context, WidgetRef ref, Function setState) {
  final canSync = ref.watch(userProvider.select((value) => value?.canDownload ?? false));

  return [
    if (canSync && !kIsWeb) const _ClientSettingsDownloadSection(),
  ];
}

class _ClientSettingsDownloadSection extends ConsumerStatefulWidget {
  const _ClientSettingsDownloadSection();

  @override
  ConsumerState<_ClientSettingsDownloadSection> createState() => _ClientSettingsDownloadSectionState();
}

class _ClientSettingsDownloadSectionState extends ConsumerState<_ClientSettingsDownloadSection> {
  String? _lastFolder;
  late Future<int> _directorySizeFuture;

  @override
  void initState() {
    super.initState();
    _lastFolder = ref.read(syncProvider.notifier).savePath;
    _directorySizeFuture = ref.read(syncProvider.notifier).directorySize;
  }

  void _refreshDirectorySize() {
    if (!mounted) return;
    setState(() {
      _lastFolder = ref.read(syncProvider.notifier).savePath;
      _directorySizeFuture = ref.read(syncProvider.notifier).directorySize;
    });
  }

  Future<void> _pickDirectory(BuildContext context, String? currentFolder, {BuildContext? dialogContext}) async {
    try {
      final selectedDirectory = await FilePicker.getDirectoryPath(
        dialogTitle: context.localized.pathEditSelect,
        initialDirectory: currentFolder,
      );
      if (!mounted) return;
      if (selectedDirectory != null) {
        await ref.read(clientSettingsProvider.notifier).setSyncPath(selectedDirectory);
        _refreshDirectorySize();
      }
      if (dialogContext != null && dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
    } catch (e) {
      if (mounted) {
        FladderSnack.show(e.toString(), context: context);
      }
    }
  }

  Future<void> _clearSyncedData(BuildContext dialogContext) async {
    try {
      await ref.read(syncProvider.notifier).removeAllSyncedData();
      _refreshDirectorySize();
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
    } catch (e) {
      if (mounted) {
        FladderSnack.show(e.toString(), context: context);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final clientSettings = ref.watch(clientSettingsProvider);
    final smartSyncSettings = ref.watch(smartSyncSettingsProvider);
    final currentFolder = ref.watch(syncProvider.notifier).savePath;

    if (currentFolder != _lastFolder) {
      _lastFolder = currentFolder;
      _directorySizeFuture = ref.read(syncProvider.notifier).directorySize;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ...settingsListGroup(
          context,
          SettingsLabelDivider(label: context.localized.downloadsTitle),
          [
            if (AdaptiveLayout.of(context).isDesktop) ...[
              SettingsListTile(
                label: Text(context.localized.downloadsPath),
                subLabel: Text(currentFolder ?? "-"),
                onTap: currentFolder != null
                    ? () async => await showDialog(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: Text(context.localized.pathEditTitle),
                            content: Text(context.localized.pathEditDesc),
                            actions: [
                              ElevatedButton(
                                onPressed: () => _pickDirectory(
                                  context,
                                  currentFolder,
                                  dialogContext: dialogContext,
                                ),
                                child: Text(context.localized.change),
                              )
                            ],
                          ),
                        )
                    : () => _pickDirectory(context, currentFolder),
                trailing: currentFolder?.isNotEmpty == true
                    ? IconButton(
                        color: Theme.of(context).colorScheme.error,
                        onPressed: () async => await showDialog(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            title: Text(context.localized.pathClearTitle),
                            content: Text(context.localized.pathEditDesc),
                            actions: [
                              ElevatedButton(
                                onPressed: () async {
                                  await ref.read(clientSettingsProvider.notifier).setSyncPath(null);
                                  _refreshDirectorySize();
                                  if (dialogContext.mounted) {
                                    Navigator.of(dialogContext).pop();
                                  }
                                },
                                child: Text(context.localized.clear),
                              )
                            ],
                          ),
                        ),
                        icon: const Icon(IconsaxPlusLinear.folder_minus),
                      )
                    : null,
              ),
            ],
            FutureBuilder<int>(
              future: _directorySizeFuture,
              builder: (context, snapshot) {
                final data = snapshot.data ?? 0;
                return SettingsListTile(
                  label: Text(context.localized.downloadsSyncedData),
                  subLabel: Text(data.byteFormat ?? ""),
                  onTap: () {
                    showDefaultAlertDialog(
                      context,
                      context.localized.downloadsClearTitle,
                      context.localized.downloadsClearDesc,
                      _clearSyncedData,
                      context.localized.clear,
                      (dialogContext) => Navigator.of(dialogContext).pop(),
                      context.localized.cancel,
                    );
                  },
                  trailing: FilledButton(
                    onPressed: () {
                      showDefaultAlertDialog(
                        context,
                        context.localized.downloadsClearTitle,
                        context.localized.downloadsClearDesc,
                        _clearSyncedData,
                        context.localized.clear,
                        (dialogContext) => Navigator.of(dialogContext).pop(),
                        context.localized.cancel,
                      );
                    },
                    child: Text(context.localized.clear),
                  ),
                );
              },
            ),
            SettingsListTile(
              label: Text(context.localized.clientSettingsRequireWifiTitle),
              subLabel: Text(context.localized.clientSettingsRequireWifiDesc),
              onTap: () => ref.read(clientSettingsProvider.notifier).setRequireWifi(!clientSettings.requireWifi),
              trailing: Switch(
                value: clientSettings.requireWifi,
                onChanged: (value) => ref.read(clientSettingsProvider.notifier).setRequireWifi(value),
              ),
            ),
            SettingsListTile(
              label: const Text("Quality"),
              subLabel: Text(clientSettings.transcodeDownloadModel.label(context)),
              onTap: () => showTranscodeSettingsPopup(
                context: context,
                current: clientSettings.transcodeDownloadModel,
                onChanged: (value) {
                  ref.read(clientSettingsProvider.notifier).update(
                        (current) => current.copyWith(transcodeDownloadModel: value),
                      );
                },
              ),
            ),
            SettingsListTile(
              label: const Text("Music Quality"),
              subLabel: Text(clientSettings.transcodeMusicDownloadModel.label(context)),
              onTap: () => showTranscodeMusicSettingsPopup(
                context: context,
                current: clientSettings.transcodeMusicDownloadModel,
                onChanged: (value) {
                  ref.read(clientSettingsProvider.notifier).update(
                        (current) => current.copyWith(transcodeMusicDownloadModel: value),
                      );
                },
              ),
            ),
            SettingsListTile(
              label: Text(context.localized.maxConcurrentDownloadsTitle),
              subLabel: Text(context.localized.maxConcurrentDownloadsDesc),
              trailing: SizedBox(
                width: 150,
                child: IntInputField(
                  value: clientSettings.maxConcurrentDownloads,
                  onSubmitted: (value) {
                    if (value != null) {
                      ref.read(clientSettingsProvider.notifier).update(
                            (current) => current.copyWith(
                              maxConcurrentDownloads: value,
                            ),
                          );

                      ref.read(backgroundDownloaderProvider.notifier).setMaxConcurrent(value);
                    }
                  },
                ),
              ),
            ),
            SettingsListTile(
              label: const Text("Auto-delete watched downloads"),
              subLabel: const Text("Automatically remove local media files after an item is marked watched"),
              onTap: () => ref
                  .read(smartSyncSettingsProvider.notifier)
                  .setAutoDeleteWatchedDownloads(!smartSyncSettings.autoDeleteWatchedDownloads),
              trailing: Switch(
                value: smartSyncSettings.autoDeleteWatchedDownloads,
                onChanged: (value) =>
                    ref.read(smartSyncSettingsProvider.notifier).setAutoDeleteWatchedDownloads(value),
              ),
            ),
            SettingsListTileEnum(
              label: const Text("Download next unwatched episodes"),
              subLabel: const Text("Quick-download episode count shown on series and season pages"),
              current: SmartSyncSettings.countLabel(smartSyncSettings.autoDownloadNextCount),
              itemBuilder: (context) => SmartSyncSettings.nextEpisodeCountOptions
                  .map(
                    (count) => ItemActionButton(
                      selected: smartSyncSettings.autoDownloadNextCount == count,
                      label: Text(SmartSyncSettings.countLabel(count)),
                      action: () => ref.read(smartSyncSettingsProvider.notifier).setAutoDownloadNextCount(count),
                    ),
                  )
                  .toList(),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
