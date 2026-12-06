import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/models/library_filter_model.dart';
import 'package:fladder/models/library_filters_model.dart';
import 'package:fladder/providers/library_filters_provider.dart';
import 'package:fladder/providers/library_search_provider.dart';
import 'package:fladder/providers/views_provider.dart';
import 'package:fladder/screens/shared/default_alert_dialog.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/adaptive_layout/adaptive_layout.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/map_bool_helper.dart';
import 'package:fladder/util/option_dialogue.dart';
import 'package:fladder/widgets/shared/item_actions.dart';

Future<void> showSavedFilters(
  BuildContext context,
  Key providerKey,
) {
  return showDialog(
    context: context,
    builder: (context) => LibrarySavedFiltersDialogue(
      providerKey: providerKey,
    ),
  );
}

class LibrarySavedFiltersDialogue extends ConsumerStatefulWidget {
  final Key providerKey;

  const LibrarySavedFiltersDialogue({
    super.key,
    required this.providerKey,
  });

  @override
  ConsumerState<LibrarySavedFiltersDialogue> createState() => _LibrarySavedFiltersDialogueState();
}

class _LibrarySavedFiltersDialogueState extends ConsumerState<LibrarySavedFiltersDialogue> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _isCurrentFilter(LibraryFilterModel filter, LibraryFilterModel currentFilters) {
    return filter == currentFilters;
  }

  @override
  Widget build(BuildContext context) {
    final provider = ref.watch(librarySearchProvider(widget.providerKey).notifier);

    final folderOverwrite =
        ref.watch(librarySearchProvider(widget.providerKey).select((value) => value.folderOverwrite));
    final views = ref.watch(librarySearchProvider(widget.providerKey).select((value) => value.views.included));

    final currentFilters = ref.watch(librarySearchProvider(widget.providerKey).select((value) => value.filters));

    final filters = ref.watch(provider.filterProvider);
    final filterProvider = ref.watch(provider.filterProvider.notifier);

    final anyFilterSelected = filters.any(
      (element) => _isCurrentFilter(element.filter, currentFilters),
    );

    final activeLibraries = views.map((e) => e.name).join(", ");
    final folderNames = folderOverwrite.included.map((e) => e.name).join(", ");
    final libraryNames = folderNames.isNotEmpty ? folderNames : activeLibraries;

    List<ItemActionButton> filterActions(LibraryFiltersModel filter, bool isCurrentFilter) => [
          ItemActionButton(
            label: Text(context.localized.applyFilter),
            action: isCurrentFilter
                ? null
                : () {
                    provider.loadModel(filter);
                  },
            icon: const Icon(IconsaxPlusBold.filter_add),
          ),
          if (views.length == 1 || folderOverwrite.included.length == 1)
            ItemActionButton(
              label: Text(context.localized.defaultFilterForLibrary),
              backgroundColor: filter.isFavourite ? Colors.yellowAccent.shade700.withValues(alpha: 0.5) : null,
              foregroundColor: filter.isFavourite ? Colors.yellowAccent : null,
              action: () => filterProvider.saveFilter(filter.copyWith(isFavourite: !filter.isFavourite)),
              icon: Icon(
                color: filter.isFavourite ? Colors.yellowAccent : null,
                filter.isFavourite ? IconsaxPlusBold.star_1 : IconsaxPlusLinear.star_1,
              ),
            ),
          ItemActionButton(
            label: Text(context.localized.updateFilterForLibrary),
            action: isCurrentFilter ? null : () => provider.updateFilter(filter),
            icon: const Icon(IconsaxPlusBold.refresh),
          ),
        ];

    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 4,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "${context.localized.filter(filters.length)} for $libraryNames",
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (filters.isNotEmpty) ...[
              const Divider(),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    ...filters.map(
                      (filter) {
                        final isCurrentFilter = _isCurrentFilter(filter.filter, currentFilters);
                        return FilterListItem(
                          filter: filter,
                          isCurrentFilter: isCurrentFilter,
                          moreActions: filterActions(filter, isCurrentFilter),
                          showIcon: false,
                        );
                      },
                    ),
                  ],
                ),
              ),
              const Divider(),
            ],
            if (!anyFilterSelected)
              Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: OutlinedTextField(
                            controller: _controller,
                            label: context.localized.name,
                            onChanged: (value) => setState(() {}),
                            onSubmitted: (value) {
                              if (value.isNotEmpty) {
                                provider.saveFiltersNew(value);
                                _controller.clear();
                              }
                            },
                          ),
                        ),
                        FilledButton(
                          onPressed: _controller.text.isEmpty
                              ? null
                              : () {
                                  provider.saveFiltersNew(_controller.text);
                                  _controller.clear();
                                  setState(() {});
                                },
                          child: Row(
                            spacing: 8,
                            children: [
                              Text(context.localized.save),
                              const Icon(IconsaxPlusLinear.save_2),
                            ],
                          ),
                        )
                      ],
                    ),
                  ),
                ),
              )
          ],
        ),
      ),
    );
  }
}

class FilterListItem extends ConsumerStatefulWidget {
  final bool isCurrentFilter;
  final LibraryFiltersModel filter;
  final List<ItemActionButton> moreActions;
  final bool showIcon;
  const FilterListItem({
    super.key,
    this.isCurrentFilter = false,
    required this.filter,
    this.moreActions = const [],
    this.showIcon = true,
  });

  @override
  ConsumerState<FilterListItem> createState() => _FilterListItemState();
}

class _FilterListItemState extends ConsumerState<FilterListItem> {
  late final TextEditingController _nameController = TextEditingController(text: widget.filter.name);

  @override
  void didUpdateWidget(covariant FilterListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filter.name != widget.filter.name && _nameController.text != widget.filter.name) {
      _nameController.text = widget.filter.name;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = widget.filter;
    final smallSize = AdaptiveLayout.viewSizeOf(context) <= ViewSize.phone;
    final filterProvider = ref.read(libraryFiltersProvider([]).notifier);

    final views = ref.watch(viewsProvider).views;

    List<ItemActionButton> filterActions(LibraryFiltersModel filter) {
      return [
        ...widget.moreActions,
        ItemActionButton(
          label: Text(context.localized.addTo),
          backgroundColor: filter.sortKeys.hasEnabled
              ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.75)
              : null,
          foregroundColor: filter.sortKeys.hasEnabled ? Theme.of(context).colorScheme.onPrimaryContainer : null,
          action: () async {
            final newItems = await openMultiSelectOptions<FilterSortKey>(
              context,
              label: context.localized.addTo,
              items: FilterSortKey.values,
              allowMultiSelection: true,
              forceAtLeastOne: false,
              selected: filter.sortKeys.included,
              itemBuilder: (type, selected, tap) => CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: selected,
                onChanged: (value) => tap(),
                title: Row(
                  spacing: 4,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(type.icon, size: 16),
                    Flexible(
                      child: Text(type.label(context)),
                    ),
                  ],
                ),
              ),
            );
            if (!mounted) return;
            filterProvider.saveFilter(filter.copyWith(
              sortKeys: {
                for (final key in FilterSortKey.values) key: newItems.contains(key),
              },
            ));
          },
          icon: const Icon(
            IconsaxPlusBold.menu,
          ),
        ),
        ItemActionButton(
          label: Text(context.localized.delete),
          action: () {
            showDefaultAlertDialog(
              context,
              context.localized.removeFilterForLibrary(filter.name),
              context.localized.deleteFilterConfirmation,
              (context) {
                filterProvider.removeFilter(filter);
                Navigator.of(context).pop();
              },
              context.localized.delete,
              (context) {
                Navigator.of(context).pop();
              },
              context.localized.cancel,
            );
          },
          backgroundColor: Theme.of(context).colorScheme.errorContainer,
          foregroundColor: Theme.of(context).colorScheme.onErrorContainer,
          icon: const Icon(IconsaxPlusLinear.trash),
        ),
      ];
    }

    return Container(
      key: ValueKey(filter.id),
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: widget.isCurrentFilter
              ? Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.75)
              : Theme.of(context).colorScheme.surfaceContainer,
        ),
        padding: const EdgeInsets.only(left: 6, right: 8, top: 6, bottom: 6),
        child: Row(
          spacing: 8,
          children: [
            if (widget.showIcon)
              filter.createIcon(
                    context,
                    usePostersForLibrary: true,
                    views: views,
                    expandedSideBar: true,
                    selected: false,
                  ) ??
                  const SizedBox.shrink(),
            Expanded(
              child: OutlinedTextField(
                controller: _nameController,
                onSubmitted: (value) => filterProvider.saveFilter(
                  filter.copyWith(name: value),
                ),
              ),
            ),
            if (smallSize)
              PopupMenuButton(
                icon: const Icon(IconsaxPlusLinear.more),
                itemBuilder: (context) => filterActions(filter).map((e) => e.toPopupMenuItem(useIcons: true)).toList(),
              )
            else
              ...filterActions(filter).map((e) => e.toButton()),
          ],
        ),
      ),
    );
  }
}
