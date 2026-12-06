import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/sleep_timer_provider.dart';

Future<void> showSleepTimerDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _SleepTimerDialog(),
  );
}

class _SleepTimerDialog extends ConsumerWidget {
  const _SleepTimerDialog();

  static const List<int> _presetMinutes = [15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sleepTimer = ref.watch(sleepTimerProvider);
    final notifier = ref.read(sleepTimerProvider.notifier);

    return AlertDialog(
      title: const Row(
        spacing: 8,
        children: [
          Icon(IconsaxPlusLinear.timer_1),
          Text('Sleep timer'),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            if (sleepTimer.isActive)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      sleepTimer.mode == SleepTimerMode.endOfItem
                          ? 'Stops at end of video'
                          : 'Pauses in ${sleepTimer.fullLabel}',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    if (sleepTimer.mode == SleepTimerMode.duration)
                      TextButton(
                        onPressed: () => notifier.addMinutes(5),
                        child: const Text('+5m'),
                      ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Off'),
                  selected: !sleepTimer.isActive,
                  onSelected: (_) {
                    notifier.cancel();
                    Navigator.of(context).pop();
                  },
                ),
                for (final minutes in _presetMinutes)
                  ChoiceChip(
                    label: Text('$minutes min'),
                    selected: sleepTimer.mode == SleepTimerMode.duration &&
                        (sleepTimer.remaining.inSeconds / 60).ceil() == minutes,
                    onSelected: (_) {
                      notifier.setDuration(Duration(minutes: minutes));
                      Navigator.of(context).pop();
                    },
                  ),
                ChoiceChip(
                  label: const Text('End of video'),
                  selected: sleepTimer.mode == SleepTimerMode.endOfItem,
                  onSelected: (_) {
                    notifier.setEndOfItem();
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (sleepTimer.isActive)
          TextButton(
            onPressed: () {
              notifier.cancel();
              Navigator.of(context).pop();
            },
            child: const Text('Cancel timer'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
