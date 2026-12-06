import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/models/view_model.dart';
import 'package:fladder/providers/control_panel/control_users_provider.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/util/localization_helper.dart';

class UserAccessTab extends ConsumerWidget {
  final UserPolicy? currentPolicy;
  final List<ViewModel> views;
  final List<DeviceInfoDto> devices;

  const UserAccessTab({
    required this.currentPolicy,
    required this.views,
    required this.devices,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.read(controlUsersProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...settingsListGroup(
          context,
          SettingsLabelDivider(label: context.localized.libraryAccess),
          [
            Column(
              children: [
                SettingsListTileCheckbox(
                  label: Text(context.localized.enableAllLibraries),
                  onChanged: (value) => provider.updateSelectedUserPolicy(
                    currentPolicy?.copyWith(enableAllFolders: value),
                  ),
                  value: currentPolicy?.enableAllFolders ?? false,
                ),
                if (currentPolicy?.enableAllFolders == false)
                  ...views.map(
                    (library) => SettingsListTileCheckbox(
                      label: Text(library.name),
                      onChanged: (value) => provider.updateSelectedUserPolicy(
                        currentPolicy?.copyWith(
                          enabledFolders: currentPolicy?.enabledFolders?.contains(library.id) == true
                              ? (currentPolicy?.enabledFolders ?? []).where((id) => id != library.id).toList()
                              : [...(currentPolicy?.enabledFolders ?? []), library.id],
                        ),
                      ),
                      value: currentPolicy?.enabledFolders?.contains(library.id) ?? false,
                    ),
                  ),
              ],
            ),
            Column(
              children: [
                SettingsListTileCheckbox(
                  label: Text(context.localized.enableAllDevices),
                  onChanged: (value) {
                    final validDeviceIds = devices
                        .map((e) => e.id)
                        .whereType<String>()
                        .where((id) => id.isNotEmpty)
                        .toList();
                    if (value == false) {
                      return provider.updateSelectedUserPolicy(
                        currentPolicy?.copyWith(
                          enableAllDevices: value,
                          enabledDevices: validDeviceIds,
                        ),
                      );
                    }
                    return provider.updateSelectedUserPolicy(
                      currentPolicy?.copyWith(
                        enableAllDevices: value,
                        enabledDevices: [],
                      ),
                    );
                  },
                  value: currentPolicy?.enableAllDevices ?? false,
                ),
                if (currentPolicy?.enableAllDevices == false)
                  ...devices.where((d) => d.id != null && d.id!.isNotEmpty).map(
                    (device) {
                      final deviceId = device.id!;
                      final existing = (currentPolicy?.enabledDevices ?? [])
                          .where((id) => id.isNotEmpty)
                          .toList();
                      return SettingsListTileCheckbox(
                        label: Text("${device.name ?? ""} - ${device.appName ?? ""}"),
                        onChanged: (value) => provider.updateSelectedUserPolicy(
                          currentPolicy?.copyWith(
                            enabledDevices: existing.contains(deviceId)
                                ? existing.where((id) => id != deviceId).toList()
                                : [...existing, deviceId],
                          ),
                        ),
                        value: existing.contains(deviceId),
                      );
                    },
                  )
              ],
            )
          ],
        ),
      ],
    );
  }
}
