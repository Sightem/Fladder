import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/jellyfin/jellyfin_open_api.swagger.dart';
import 'package:fladder/providers/control_panel/control_tuner_edit_provider.dart';
import 'package:fladder/screens/control_panel/control_livetv/device_discovery_dialog.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/widgets/shared/enum_selection.dart';
import 'package:fladder/widgets/shared/item_actions.dart';

class TunerHostEditDialog extends ConsumerStatefulWidget {
  final TunerHostInfo? tunerHost;

  const TunerHostEditDialog({super.key, this.tunerHost});

  @override
  ConsumerState<TunerHostEditDialog> createState() => _TunerHostEditDialogState();
}

class _TunerHostEditDialogState extends ConsumerState<TunerHostEditDialog> {
  late final TextEditingController _friendlyNameController;
  late final TextEditingController _urlController;
  late final TextEditingController _userAgentController;
  late final TextEditingController _tunerCountController;
  late final TextEditingController _fallbackBitrateController;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(controlTunerEditProvider(widget.tunerHost));
    _friendlyNameController = TextEditingController(text: initial.friendlyName);
    _urlController = TextEditingController(text: initial.url);
    _userAgentController = TextEditingController(text: initial.userAgent);
    _tunerCountController = TextEditingController(text: initial.tunerCount.toString());
    _fallbackBitrateController = TextEditingController(text: initial.fallbackBitrateMbps.toString());
  }

  @override
  void dispose() {
    _friendlyNameController.dispose();
    _urlController.dispose();
    _userAgentController.dispose();
    _tunerCountController.dispose();
    _fallbackBitrateController.dispose();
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

  Future<void> _discoverDevices() async {
    final selected = await showDialog<TunerHostInfo>(
      context: context,
      barrierDismissible: false,
      builder: (context) => DeviceDiscoveryDialog(
        onDiscover: () => ref.read(controlTunerEditProvider(widget.tunerHost).notifier).discoverDevices(),
      ),
    );

    if (!mounted) return;
    if (selected != null) {
      ref.read(controlTunerEditProvider(widget.tunerHost).notifier).addDiscoveredDevice(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(controlTunerEditProvider(widget.tunerHost), (previous, next) {
      if (previous?.friendlyName != next.friendlyName) {
        _syncController(_friendlyNameController, next.friendlyName);
      }
      if (previous?.url != next.url) {
        _syncController(_urlController, next.url);
      }
      if (previous?.userAgent != next.userAgent) {
        _syncController(_userAgentController, next.userAgent);
      }
      if (previous?.tunerCount != next.tunerCount && int.tryParse(_tunerCountController.text) != next.tunerCount) {
        _syncController(_tunerCountController, next.tunerCount.toString());
      }
      if (previous?.fallbackBitrateMbps != next.fallbackBitrateMbps &&
          int.tryParse(_fallbackBitrateController.text) != next.fallbackBitrateMbps) {
        _syncController(_fallbackBitrateController, next.fallbackBitrateMbps.toString());
      }
    });

    final state = ref.watch(controlTunerEditProvider(widget.tunerHost));
    final notifier = ref.read(controlTunerEditProvider(widget.tunerHost).notifier);

    return AlertDialog(
      title: Text(widget.tunerHost == null ? context.localized.addTunerDevice : context.localized.editTunerDevice),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!state.isEditMode) ...[
              FilledButton.icon(
                onPressed: _discoverDevices,
                icon: const Icon(Icons.search),
                label: Text(context.localized.detectDevices),
              ),
              const SizedBox(height: 16),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.localized.type(1),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                EnumBox(
                  current: state.selectedType.displayName,
                  itemBuilder: (context) => state.isEditMode
                      ? []
                      : TunerType.values
                          .map(
                            (type) => ItemActionButton(
                              label: Text(type.displayName),
                              action: () => notifier.updateType(type),
                            ),
                          )
                          .toList(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedTextField(
              controller: _friendlyNameController,
              label: context.localized.friendlyName,
              onChanged: notifier.updateFriendlyName,
            ),
            const SizedBox(height: 8),
            if (state.selectedType == TunerType.m3u) ..._buildM3uFields(context, state, notifier),
            if (state.selectedType == TunerType.hdhomerun) ..._buildHdhomerunFields(context, state, notifier),
            if (state.selectedType == TunerType.satip) ..._buildSatIpFields(context, state, notifier),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.localized.cancel),
        ),
        TextButton(
          onPressed: () {
            if (state.url.trim().isEmpty) {
              FladderSnack.show(
                state.selectedType == TunerType.m3u
                    ? context.localized.fileOrUrl
                    : context.localized.tunerIpAddress,
                context: context,
              );
              return;
            }
            final tunerHost = notifier.buildTunerHostInfo();
            Navigator.of(context).pop(tunerHost);
          },
          child: Text(context.localized.save),
        ),
      ],
    );
  }

  List<Widget> _buildM3uFields(BuildContext context, ControlTunerEditModel state, ControlTunerEdit notifier) {
    return [
      OutlinedTextField(
        controller: _urlController,
        label: context.localized.fileOrUrl,
        onChanged: notifier.updateUrl,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _userAgentController,
        label: context.localized.userAgentOptional,
        onChanged: notifier.updateUserAgent,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _tunerCountController,
        label: context.localized.concurrentStreams,
        placeHolder: context.localized.concurrentStreamsHint,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateTunerCount,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _fallbackBitrateController,
        label: context.localized.fallbackMaxBitrate,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateFallbackBitrate,
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        title: Text(context.localized.allowFmp4Container),
        value: state.allowFmp4Container,
        onChanged: notifier.updateAllowFmp4Container,
      ),
      SwitchListTile(
        title: Text(context.localized.allowStreamSharing),
        value: state.allowStreamSharing,
        onChanged: notifier.updateAllowStreamSharing,
      ),
      SwitchListTile(
        title: Text(context.localized.enableStreamLooping),
        value: state.enableStreamLooping,
        onChanged: notifier.updateEnableStreamLooping,
      ),
      SwitchListTile(
        title: Text(context.localized.ignoreDts),
        value: state.ignoreDts,
        onChanged: notifier.updateIgnoreDts,
      ),
      SwitchListTile(
        title: Text(context.localized.readAtNativeFramerate),
        value: state.readAtNativeFramerate,
        onChanged: notifier.updateReadAtNativeFramerate,
      ),
    ];
  }

  List<Widget> _buildHdhomerunFields(BuildContext context, ControlTunerEditModel state, ControlTunerEdit notifier) {
    return [
      OutlinedTextField(
        controller: _urlController,
        label: context.localized.tunerIpAddress,
        onChanged: notifier.updateUrl,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _fallbackBitrateController,
        label: context.localized.fallbackMaxBitrate,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateFallbackBitrate,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _tunerCountController,
        label: context.localized.concurrentStreams,
        placeHolder: context.localized.concurrentStreamsHint,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateTunerCount,
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        title: Text(context.localized.importFavoritesOnly),
        value: state.importFavoritesOnly,
        onChanged: notifier.updateImportFavoritesOnly,
      ),
      SwitchListTile(
        title: Text(context.localized.allowHWTranscoding),
        value: state.allowHWTranscoding,
        onChanged: notifier.updateAllowHWTranscoding,
      ),
    ];
  }

  List<Widget> _buildSatIpFields(BuildContext context, ControlTunerEditModel state, ControlTunerEdit notifier) {
    return [
      OutlinedTextField(
        controller: _urlController,
        label: context.localized.tunerIpAddress,
        onChanged: notifier.updateUrl,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _tunerCountController,
        label: context.localized.concurrentStreams,
        placeHolder: context.localized.concurrentStreamsHint,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateTunerCount,
      ),
      const SizedBox(height: 8),
      OutlinedTextField(
        controller: _fallbackBitrateController,
        label: context.localized.fallbackMaxBitrate,
        keyboardType: TextInputType.number,
        onChanged: notifier.updateFallbackBitrate,
      ),
    ];
  }
}
