import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/control_panel/control_libraries_provider.dart';
import 'package:fladder/screens/control_panel/control_library_edit/control_library_location.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/screens/shared/default_alert_dialog.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/util/localization_helper.dart';

class LocationEditorSection extends ConsumerWidget {
  final VirtualFolderInfo selectedFolder;

  const LocationEditorSection({
    required this.selectedFolder,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.read(controlLibrariesProvider.notifier);
    final isNewFolder = ref.watch(controlLibrariesProvider.select((s) => s.newVirtualFolder != null));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...settingsListGroup(
          context,
          SettingsLabelDivider(label: selectedFolder.name ?? ""),
          [
            ControlLibraryLocationEditor(
              library: selectedFolder,
              onAdd: (folder) async {
                final error = await provider.addLibraryLocation(
                  selectedFolder.itemId,
                  selectedFolder.name ?? "",
                  folder,
                );
                if (!context.mounted) return;
                if (error != null) {
                  FladderSnack.show(error, context: context);
                }
              },
              onRemove: (folder) async {
                if (isNewFolder) {
                  await provider.removeLibraryLocation(
                    selectedFolder.itemId,
                    selectedFolder.name ?? "",
                    folder,
                  );
                  return;
                }
                await showDefaultAlertDialog(
                  context,
                  context.localized.delete,
                  folder,
                  (dialogContext) async {
                    final error = await provider.removeLibraryLocation(
                      selectedFolder.itemId,
                      selectedFolder.name ?? "",
                      folder,
                    );
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop();
                    }
                    if (!context.mounted) return;
                    if (error != null) {
                      FladderSnack.show(error, context: context);
                    }
                  },
                  context.localized.delete,
                  (dialogContext) {
                    Navigator.of(dialogContext).pop();
                  },
                  context.localized.cancel,
                );
              },
            ),
          ],
        ),
      ],
    );
  }
}
