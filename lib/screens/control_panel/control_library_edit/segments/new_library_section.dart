import 'package:material_ui/material_ui.dart';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/control_panel/control_libraries_provider.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/string_extensions.dart';
import 'package:fladder/widgets/shared/enum_selection.dart';
import 'package:fladder/widgets/shared/item_actions.dart';

class NewLibrarySection extends ConsumerStatefulWidget {
  final VirtualFolderInfo selectedFolder;
  const NewLibrarySection({
    required this.selectedFolder,
    super.key,
  });

  @override
  ConsumerState<NewLibrarySection> createState() => _NewLibrarySectionState();
}

class _NewLibrarySectionState extends ConsumerState<NewLibrarySection> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.selectedFolder.name ?? '');
  }

  @override
  void didUpdateWidget(covariant NewLibrarySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextName = widget.selectedFolder.name ?? '';
    if (nextName != _nameController.text) {
      _nameController.value = TextEditingValue(
        text: nextName,
        selection: TextSelection.collapsed(offset: nextName.length),
      );
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _updateName(String value) {
    ref.read(controlLibrariesProvider.notifier).updateNewFolder(
          widget.selectedFolder.copyWith(
            name: value,
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final provider = ref.read(controlLibrariesProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...settingsListGroup(
          context,
          SettingsLabelDivider(label: context.localized.newLibrary),
          [
            SettingsListTile(
              label: Text(context.localized.name),
              trailing: OutlinedTextField(
                placeHolder: context.localized.name,
                controller: _nameController,
                onChanged: _updateName,
                onSubmitted: _updateName,
              ),
            ),
            SettingsListTile(
              label: Text(context.localized.contentType),
              trailing: EnumBox(
                current: widget.selectedFolder.collectionType?.name.toUpperCaseSplit() ?? context.localized.none,
                itemBuilder: (context) => CollectionTypeOptions.values
                    .whereNot((value) => value == CollectionTypeOptions.swaggerGeneratedUnknown)
                    .map(
                      (type) => ItemActionButton(
                        label: Text((type.value ?? "").toUpperCaseSplit()),
                        action: () {
                          provider.updateNewLibraryType(type);
                        },
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
