import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/video_picture_provider.dart';

Future<void> showVideoPictureDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.1),
    builder: (context) => const _VideoPictureDialog(),
  );
}

class _VideoPictureDialog extends ConsumerWidget {
  const _VideoPictureDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(videoPictureProvider);
    final notifier = ref.read(videoPictureProvider.notifier);

    Widget sliderRow(String label, int value, ValueChanged<int> onChanged) {
      return Row(
        children: [
          SizedBox(
            width: 82,
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(
            child: Slider(
              min: -50,
              max: 50,
              divisions: 100,
              value: value.toDouble(),
              onChanged: (v) => onChanged(v.round()),
            ),
          ),
          SizedBox(
            width: 36,
            child: Text(
              value > 0 ? '+$value' : '$value',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: value == 0 ? FontWeight.normal : FontWeight.bold,
                    color: value == 0 ? null : Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
        ],
      );
    }

    return Dialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer.withValues(alpha: 0.86),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      spacing: 8,
                      children: [
                        const Icon(IconsaxPlusLinear.colorfilter),
                        Text('Picture & Filters', style: Theme.of(context).textTheme.titleLarge),
                      ],
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(IconsaxPlusBold.close_circle),
                    ),
                  ],
                ),
                sliderRow('Brightness', settings.brightness, (v) => notifier.update(settings.copyWith(brightness: v))),
                sliderRow('Contrast', settings.contrast, (v) => notifier.update(settings.copyWith(contrast: v))),
                sliderRow('Saturation', settings.saturation, (v) => notifier.update(settings.copyWith(saturation: v))),
                sliderRow('Gamma', settings.gamma, (v) => notifier.update(settings.copyWith(gamma: v))),
                sliderRow('Hue', settings.hue, (v) => notifier.update(settings.copyWith(hue: v))),
                const Divider(height: 12),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Deband'),
                  subtitle: const Text('Smooths dark-scene color banding in 8-bit encodes'),
                  value: settings.deband,
                  onChanged: (v) => notifier.update(settings.copyWith(deband: v == true)),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Deinterlace'),
                  subtitle: const Text('Fixes combing artifacts on interlaced broadcasts/DVDs'),
                  value: settings.deinterlace,
                  onChanged: (v) => notifier.update(settings.copyWith(deinterlace: v == true)),
                ),
                if (settings.isModified)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: notifier.reset,
                      child: const Text('Reset to defaults'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
