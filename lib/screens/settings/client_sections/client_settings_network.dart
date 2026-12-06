import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/screens/settings/settings_list_tile.dart';
import 'package:fladder/screens/settings/widgets/network_security_dialog.dart';
import 'package:fladder/screens/settings/widgets/settings_label_divider.dart';
import 'package:fladder/screens/settings/widgets/settings_list_group.dart';
import 'package:fladder/screens/settings/widgets/settings_message_box.dart';
import 'package:fladder/util/http_overrides_helper.dart';

/// Builds the "Network & Security" section for [ClientSettingsPage].
List<Widget> buildClientSettingsNetwork(BuildContext context, WidgetRef ref) {
  final settings = ref.watch(networkSettingsProvider);
  final headerCount = settings.customHeaders.length;
  final headerSummary = headerCount == 0
      ? 'None configured'
      : '$headerCount header${headerCount == 1 ? '' : 's'}: ${settings.customHeaders.keys.join(', ')}';

  return settingsListGroup(
    context,
    const SettingsLabelDivider(label: 'Network & Security'),
    <Widget>[
      if (!kIsWeb && isTlsOverrideSupported) ...<Widget>[
        SettingsListTile(
          label: const Text('Trust self-signed certificates'),
          subLabel: const Text('Allow HTTPS connections with self-signed or custom CA certificates'),
          onTap: () => ref
              .read(networkSettingsProvider.notifier)
              .setAllowSelfSignedCerts(!settings.allowSelfSignedCerts),
          trailing: Switch(
            value: settings.allowSelfSignedCerts,
            onChanged: (value) => ref.read(networkSettingsProvider.notifier).setAllowSelfSignedCerts(value),
          ),
        ),
        if (settings.allowSelfSignedCerts)
          const SettingsMessageBox(
            'Self-signed TLS trust is enabled. Certificate verification is bypassed.',
            messageType: MessageType.warning,
          ),
      ],
      SettingsListTile(
        label: const Text('Custom HTTP Headers'),
        subLabel: Text(headerSummary),
        trailing: const Icon(IconsaxPlusLinear.security_user),
        onTap: () => showNetworkSecurityDialog(context),
      ),
    ],
  );
}
