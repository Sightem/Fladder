import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/localization_helper.dart';

String timePickerString(BuildContext context, Duration? duration) {
  if (duration == null) return context.localized.never;
  if (duration.inSeconds <= 0) return context.localized.immediately;

  final days = duration.inDays;
  final hours = duration.inHours % 24;
  final minutes = duration.inMinutes % 60;
  final seconds = duration.inSeconds % 60;

  final dayString = "$days ${context.localized.days(days)}";
  final hourString = "$hours ${context.localized.hours(hours)}";
  final minutesString = "$minutes ${context.localized.minutes(minutes)}";
  final secondsString = "$seconds ${context.localized.seconds(seconds)}";

  final parts = <String>[];
  if (days > 0) parts.add(dayString);
  if (hours > 0) parts.add(hourString);
  if (minutes > 0) parts.add(minutesString);
  if (seconds > 0) parts.add(secondsString);

  if (parts.isEmpty) return context.localized.immediately;
  if (parts.length == 1) return parts.first;

  return parts.reduce((a, b) => context.localized.timeAndAnnotation(a, b));
}

Future<Duration?> showSimpleDurationPicker({
  required BuildContext context,
  required Duration initialValue,
  bool showNever = true,
}) async {
  Duration? duration;
  await showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.localized.selectTime),
      content: SimpleDurationPicker(
        initialValue: initialValue,
        onChanged: (value) {
          duration = value;
          Navigator.of(context).pop();
        },
        showNever: showNever,
      ),
    ),
  );
  return duration;
}

class SimpleDurationPicker extends StatefulWidget {
  final Duration initialValue;
  final ValueChanged<Duration?> onChanged;
  final bool showNever;
  const SimpleDurationPicker({required this.initialValue, required this.onChanged, required this.showNever, super.key});

  @override
  State<SimpleDurationPicker> createState() => _SimpleDurationPickerState();
}

class _SimpleDurationPickerState extends State<SimpleDurationPicker> {
  late final TextEditingController minuteTextController;
  late final TextEditingController secondsTextController;

  @override
  void initState() {
    super.initState();
    minuteTextController = TextEditingController(text: widget.initialValue.inMinutes.toString().padLeft(2, '0'));
    secondsTextController = TextEditingController(text: (widget.initialValue.inSeconds % 60).toString().padLeft(2, '0'));
  }

  @override
  void dispose() {
    minuteTextController.dispose();
    secondsTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 32),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedTextField(
                      controller: minuteTextController,
                      style: Theme.of(context).textTheme.displaySmall,
                      keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      borderWidth: 0,
                      textInputAction: TextInputAction.done,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.localized.minutes(0),
                      style: Theme.of(context).textTheme.labelLarge,
                    )
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  ':',
                  style: Theme.of(context).textTheme.displayMedium,
                ),
              ),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OutlinedTextField(
                      controller: secondsTextController,
                      style: Theme.of(context).textTheme.displaySmall,
                      keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      borderWidth: 0,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (value) {
                        final parsedValue = int.tryParse(value) ?? 0;
                        if (parsedValue >= 60) {
                          final currentMinutes = int.tryParse(minuteTextController.text) ?? 0;
                          secondsTextController.text = (parsedValue % 60).toString().padLeft(2, '0');
                          minuteTextController.text =
                              (currentMinutes + (parsedValue ~/ 60)).toString().padLeft(2, '0');
                        }
                      },
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.localized.seconds(0),
                      style: Theme.of(context).textTheme.labelLarge,
                    )
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            if (widget.showNever) ...{
              TextButton(
                onPressed: () => widget.onChanged(Duration.zero),
                child: Text(context.localized.never),
              ),
              const Spacer(),
            },
            TextButton(
              onPressed: () => widget.onChanged(widget.initialValue),
              child: Text(context.localized.cancel),
            ),
            if (!widget.showNever) const Spacer() else const SizedBox(width: 6),
            FilledButton(
              onPressed: () => widget.onChanged(
                Duration(
                  minutes: int.tryParse(minuteTextController.text) ?? 0,
                  seconds: int.tryParse(secondsTextController.text) ?? 0,
                ),
              ),
              child: Text(context.localized.set),
            ),
          ],
        )
      ],
    );
  }
}
