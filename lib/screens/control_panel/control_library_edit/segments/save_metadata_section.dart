import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/control_panel/control_libraries_provider.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/sortable_item_list.dart';

class SaveMetadataSection extends ConsumerWidget {
  final LibraryOptions? currentOptions;
  final LibraryOptionsResultDto? availableOptions;

  const SaveMetadataSection({
    required this.currentOptions,
    this.availableOptions,
    super.key,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ref.read(controlLibrariesProvider.notifier);
    final availableSavers = <String>{
      ...(availableOptions?.metadataSavers ?? []).map((e) => e.name).nonNulls,
      ...currentOptions?.metadataSavers ?? [],
    }.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsListChild(
          isFirst: true,
          isLast: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsLabelDivider(label: context.localized.saveMetadata),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: SortableItemList<String>(
                  items: availableSavers,
                  included: currentOptions?.metadataSavers,
                  itemBuilder: (item) => Text(item),
                  onIncludeChange: (items) {
                    provider.updateSelectedLibraryOptions(
                      currentOptions?.copyWith(
                        metadataSavers: items,
                      ),
                    );
                  },
                  onReorder: (items) {},
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
