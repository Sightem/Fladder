import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/audio_enhancement_provider.dart';

Future<void> showAudioEnhancementDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.15),
    builder: (context) => const _AudioEnhancementDialog(),
  );
}

class _AudioEnhancementDialog extends ConsumerWidget {
  const _AudioEnhancementDialog();

  static const List<int> _boostOptions = [0, 3, 6, 9, 12];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enhancement = ref.watch(audioEnhancementProvider);
    final notifier = ref.read(audioEnhancementProvider.notifier);

    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer.withValues(alpha: 0.9),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(IconsaxPlusLinear.volume_high),
                      Text(
                        'Audio Enhancement',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(IconsaxPlusBold.close_circle),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text('Listening mode', style: Theme.of(context).textTheme.titleMedium),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in AudioEnhancementMode.values)
                        ChoiceChip(
                          label: Text(mode.label),
                          selected: enhancement.mode == mode,
                          onSelected: (_) => notifier.setMode(mode),
                        ),
                    ],
                  ),
                  Text(
                    enhancement.mode.description,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              const Divider(height: 1),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text('Volume boost', style: Theme.of(context).textTheme.titleMedium),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final db in _boostOptions)
                        ChoiceChip(
                          label: Text(db == 0 ? '0 dB' : '+$db dB'),
                          selected: enhancement.boostDb == db,
                          onSelected: (_) => notifier.setBoostDb(db),
                        ),
                    ],
                  ),
                  Text(
                    'Applies a peak limiter automatically to prevent clipping.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              if (enhancement.isActive)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: notifier.reset,
                    child: const Text('Reset'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
