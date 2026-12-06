import 'package:material_ui/material_ui.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/providers/control_panel/control_server_provider.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/screens/settings/settings_scaffold.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/input_fields.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/filled_button_await.dart';
import 'package:fladder/widgets/shared/pull_to_refresh.dart';

@RoutePage()
class ControlServerPage extends ConsumerStatefulWidget {
  const ControlServerPage({super.key});

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => _ControlServerPageState();
}

class _ControlServerPageState extends ConsumerState<ControlServerPage> {
  final serverNameController = TextEditingController();
  final cachePathController = TextEditingController();
  final metadataPathController = TextEditingController();

  final maxConcurrentLibraryScanController = TextEditingController();
  final maxImageDecodingThreadsController = TextEditingController();

  @override
  void dispose() {
    serverNameController.dispose();
    cachePathController.dispose();
    metadataPathController.dispose();
    maxConcurrentLibraryScanController.dispose();
    maxImageDecodingThreadsController.dispose();
    super.dispose();
  }

  void _syncController(TextEditingController controller, String nextValue) {
    if (controller.text != nextValue) {
      controller.value = TextEditingValue(
        text: nextValue,
        selection: TextSelection.collapsed(offset: nextValue.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final serverConfig = ref.watch(controlServerProvider);
    final provider = ref.read(controlServerProvider.notifier);

    ref.listen(controlServerProvider, (previous, next) {
      if (previous?.name != next.name) {
        _syncController(serverNameController, next.name);
      }
      if (previous?.cachePath != next.cachePath) {
        _syncController(cachePathController, next.cachePath);
      }
      if (previous?.metaDataPath != next.metaDataPath) {
        _syncController(metadataPathController, next.metaDataPath);
      }
      if (previous?.maxConcurrentLibraryScan != next.maxConcurrentLibraryScan) {
        final nextScan = next.maxConcurrentLibraryScan?.toString() ?? "-";
        if (maxConcurrentLibraryScanController.text != nextScan) {
          maxConcurrentLibraryScanController.text = nextScan;
        }
      }
      if (previous?.maxImageDecodingThreads != next.maxImageDecodingThreads) {
        final nextThreads = next.maxImageDecodingThreads?.toString() ?? "-";
        if (maxImageDecodingThreadsController.text != nextThreads) {
          maxImageDecodingThreadsController.text = nextThreads;
        }
      }
    });

    return PullToRefresh(
      onRefresh: () async => await provider.fetchSettings(),
      child: (context) => SettingsScaffold(
        label: context.localized.server,
        items: [
          ...settingsListGroup(
            context,
            SettingsLabelDivider(label: context.localized.settings),
            [
              SettingsListTile(
                label: Text(context.localized.serverNameLabel),
                trailing: OutlinedTextField(
                  placeHolder: context.localized.serverName,
                  controller: serverNameController,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(name: value),
                  ),
                  onSubmitted: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(name: value),
                  ),
                ),
              )
            ],
          ),
          const SizedBox(height: 12),
          ...settingsListGroup(
            context,
            SettingsLabelDivider(label: context.localized.storagePaths),
            [
              SettingsListTile(
                label: Text(context.localized.cachePath),
                trailing: OutlinedTextField(
                  placeHolder: context.localized.cachePath,
                  controller: cachePathController,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(cachePath: value),
                  ),
                  onSubmitted: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(cachePath: value),
                  ),
                ),
              ),
              SettingsListTile(
                label: Text(context.localized.metadataPath),
                trailing: OutlinedTextField(
                  placeHolder: context.localized.metadataPath,
                  controller: metadataPathController,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(metaDataPath: value),
                  ),
                  onSubmitted: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(metaDataPath: value),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...settingsListGroup(
            context,
            SettingsLabelDivider(label: context.localized.quickConnectTitle),
            [
              SettingsListTile(
                label: Text(context.localized.quickConnectTitle),
                onTap: () => provider.update(
                  ref.read(controlServerProvider).copyWith(quickConnectEnabled: !serverConfig.quickConnectEnabled),
                ),
                trailing: Switch(
                  value: serverConfig.quickConnectEnabled,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(quickConnectEnabled: value),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...settingsListGroup(
            context,
            SettingsLabelDivider(label: context.localized.performance),
            [
              SettingsListTile(
                label: Text(context.localized.maxConcurrentLibraryScanLabel),
                trailingInlineWithLabel: true,
                subLabel: Text(context.localized.maxConcurrentLibraryScanDesc),
                trailing: IntInputField(
                  controller: maxConcurrentLibraryScanController,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(maxConcurrentLibraryScan: value ?? 0),
                  ),
                  onSubmitted: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(maxConcurrentLibraryScan: value ?? 0),
                  ),
                ),
              ),
              SettingsListTile(
                label: Text(context.localized.maxImageDecodingThreadsLabel),
                trailingInlineWithLabel: true,
                subLabel: Text(context.localized.maxImageDecodingThreadsDesc),
                trailing: IntInputField(
                  controller: maxImageDecodingThreadsController,
                  onChanged: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(maxImageDecodingThreads: value ?? 0),
                  ),
                  onSubmitted: (value) => provider.update(
                    ref.read(controlServerProvider).copyWith(maxImageDecodingThreads: value ?? 0),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButtonAwait(
              onPressed: () async {
                final error = await provider.save();
                if (!mounted) return;
                if (error != null) {
                  FladderSnack.show(error, context: context);
                } else {
                  FladderSnack.show(context.localized.saved, context: context);
                }
              },
              child: Text(context.localized.save),
            ),
          )
        ],
      ),
    );
  }
}
