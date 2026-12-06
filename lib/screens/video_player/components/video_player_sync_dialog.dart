import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/settings/video_player_settings_provider.dart';
import 'package:fladder/providers/video_player_provider.dart';

Future<void> showAudioSubtitleSyncDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.15),
    builder: (context) => const _AudioSubtitleSyncDialog(),
  );
}

class _AudioSubtitleSyncDialog extends ConsumerWidget {
  const _AudioSubtitleSyncDialog();

  static String _formatOffset(Duration offset) {
    final ms = offset.inMilliseconds;
    if (ms == 0) return '0 ms';
    return '${ms > 0 ? '+' : ''}$ms ms';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioDelay = ref.watch(audioDelayOffsetProvider);
    final subOffset = ref.watch(subtitleTimingOffsetProvider);
    final player = ref.read(videoPlayerProvider);

    void setAudio(Duration value) {
      final clamped = Duration(milliseconds: value.inMilliseconds.clamp(-2000, 2000));
      ref.read(audioDelayOffsetProvider.notifier).state = clamped;
      player.setAudioDelay(clamped);
    }

    void setSub(Duration value) {
      final clamped = Duration(milliseconds: value.inMilliseconds.clamp(-10000, 10000));
      ref.read(subtitleTimingOffsetProvider.notifier).state = clamped;
      player.setSubtitleOffset(clamped);
    }

    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer.withValues(alpha: 0.88),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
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
                      const Icon(IconsaxPlusLinear.clock),
                      Text(
                        'Audio & Subtitle Sync',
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
              _SyncSection(
                label: 'Audio delay',
                valueText: _formatOffset(audioDelay),
                valueMs: audioDelay.inMilliseconds.toDouble(),
                minMs: -2000,
                maxMs: 2000,
                smallStepMs: 50,
                largeStepMs: 250,
                onChanged: (ms) => setAudio(Duration(milliseconds: ms.round())),
                onDelta: (deltaMs) => setAudio(audioDelay + Duration(milliseconds: deltaMs)),
                onReset: () => setAudio(Duration.zero),
              ),
              const Divider(height: 1),
              _SyncSection(
                label: 'Subtitle delay',
                valueText: _formatOffset(subOffset),
                valueMs: subOffset.inMilliseconds.toDouble(),
                minMs: -10000,
                maxMs: 10000,
                smallStepMs: 100,
                largeStepMs: 500,
                onChanged: (ms) => setSub(Duration(milliseconds: ms.round())),
                onDelta: (deltaMs) => setSub(subOffset + Duration(milliseconds: deltaMs)),
                onReset: () => setSub(Duration.zero),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SyncSection extends StatelessWidget {
  final String label;
  final String valueText;
  final double valueMs;
  final double minMs;
  final double maxMs;
  final int smallStepMs;
  final int largeStepMs;
  final ValueChanged<double> onChanged;
  final ValueChanged<int> onDelta;
  final VoidCallback onReset;

  const _SyncSection({
    required this.label,
    required this.valueText,
    required this.valueMs,
    required this.minMs,
    required this.maxMs,
    required this.smallStepMs,
    required this.largeStepMs,
    required this.onChanged,
    required this.onDelta,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            Text(
              valueText,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: valueMs == 0 ? null : Theme.of(context).colorScheme.primary,
                  ),
            ),
          ],
        ),
        Slider(
          min: minMs,
          max: maxMs,
          value: valueMs.clamp(minMs, maxMs),
          onChanged: onChanged,
        ),
        Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: 6,
          runSpacing: 6,
          children: [
            OutlinedButton(
              onPressed: () => onDelta(-largeStepMs),
              child: Text('-$largeStepMs'),
            ),
            OutlinedButton(
              onPressed: () => onDelta(-smallStepMs),
              child: Text('-$smallStepMs'),
            ),
            FilledButton.tonal(
              onPressed: valueMs == 0 ? null : onReset,
              child: const Text('Reset'),
            ),
            OutlinedButton(
              onPressed: () => onDelta(smallStepMs),
              child: Text('+$smallStepMs'),
            ),
            OutlinedButton(
              onPressed: () => onDelta(largeStepMs),
              child: Text('+$largeStepMs'),
            ),
          ],
        ),
      ],
    );
  }
}
