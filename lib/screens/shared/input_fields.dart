import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/localization_helper.dart';

class IntInputField extends ConsumerStatefulWidget {
  final int? value;
  final TextEditingController? controller;
  final String? placeHolder;
  final String? suffix;
  final Function(int? value)? onSubmitted;
  final Function(int? value)? onChanged;
  const IntInputField({
    this.value,
    this.controller,
    this.suffix,
    this.placeHolder,
    this.onSubmitted,
    this.onChanged,
    super.key,
  });

  @override
  ConsumerState<IntInputField> createState() => _IntInputFieldState();
}

class _IntInputFieldState extends ConsumerState<IntInputField> {
  TextEditingController? _internalController;

  TextEditingController get _effectiveController => widget.controller ?? _internalController!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _internalController = TextEditingController(text: widget.value?.toString() ?? '');
    }
  }

  @override
  void didUpdateWidget(covariant IntInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == null && oldWidget.controller != null) {
      _internalController = TextEditingController(text: widget.value?.toString() ?? '');
    } else if (widget.controller != null && oldWidget.controller == null) {
      _internalController?.dispose();
      _internalController = null;
    } else if (widget.controller == null && widget.value != oldWidget.value) {
      final newText = widget.value?.toString() ?? '';
      if (int.tryParse(_internalController!.text) != widget.value) {
        _internalController!.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(offset: newText.length),
        );
      }
    }
  }

  @override
  void dispose() {
    _internalController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 60,
        maxWidth: 135,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: OutlinedTextField(
          controller: _effectiveController,
          keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => widget.onSubmitted?.call(int.tryParse(value)),
          onChanged: (value) => widget.onChanged?.call(int.tryParse(value)),
          textAlign: TextAlign.center,
          suffix: widget.suffix,
          placeHolder: widget.placeHolder,
        ),
      ),
    );
  }
}

Future<void> openSimpleTextInput(
  BuildContext context,
  String? value,
  Function(String result) onChanged,
  String title,
  String description, {
  TextInputType keyboardType = TextInputType.url,
  String placeHolder = "http://192.168.1.1:8096, 192.168.1.1:8096",
}) {
  return showDialog(
    context: context,
    builder: (context) => _TextInputFieldDialog(
      value: value,
      title: title,
      description: description,
      onChanged: onChanged,
      keyboardType: keyboardType,
      placeHolder: placeHolder,
    ),
  );
}

class _TextInputFieldDialog extends ConsumerStatefulWidget {
  final String? value;
  final String title;
  final String description;
  final Function(String result) onChanged;
  final TextInputType keyboardType;
  final String placeHolder;
  const _TextInputFieldDialog({
    this.value,
    required this.title,
    required this.description,
    required this.onChanged,
    required this.keyboardType,
    required this.placeHolder,
  });

  @override
  ConsumerState<_TextInputFieldDialog> createState() => _TextInputFieldDialogState();
}

class _TextInputFieldDialogState extends ConsumerState<_TextInputFieldDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    widget.onChanged.call(_controller.text);
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Divider(),
            Text(
              widget.description,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const Divider(),
            ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(6),
              children: [
                OutlinedTextField(
                  controller: _controller,
                  keyboardType: widget.keyboardType,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  textAlign: TextAlign.start,
                  placeHolder: widget.placeHolder,
                )
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => context.pop(),
                  child: Text(context.localized.cancel),
                ),
                FilledButton(
                  onPressed: _submit,
                  child: Text(context.localized.save),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
