import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/providers/settings/network_settings_provider.dart';
import 'package:fladder/screens/settings/widgets/settings_message_box.dart';
import 'package:fladder/screens/shared/adaptive_dialog.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/http_overrides_helper.dart';
import 'package:fladder/util/localization_helper.dart';
import 'package:fladder/util/network_http_config.dart';

/// Shows the Network & Security configuration dialog for TLS trust and
/// custom HTTP headers.
Future<void> showNetworkSecurityDialog(BuildContext context) {
  return showDialogAdaptive(
    context: context,
    builder: (context) => const NetworkSecurityDialog(),
  );
}

class NetworkSecurityDialog extends ConsumerStatefulWidget {
  const NetworkSecurityDialog({super.key});

  @override
  ConsumerState<NetworkSecurityDialog> createState() => _NetworkSecurityDialogState();
}

class _NetworkSecurityDialogState extends ConsumerState<NetworkSecurityDialog> {
  final TextEditingController _headerKeyController = TextEditingController();
  final TextEditingController _headerValueController = TextEditingController();

  bool _maskNewValue = true;
  bool _userChangedMask = false;
  String? _errorText;

  @override
  void dispose() {
    _headerKeyController.dispose();
    _headerValueController.dispose();
    super.dispose();
  }

  void _onKeyChanged(String value) {
    if (!_userChangedMask) {
      setState(() {
        _maskNewValue = NetworkHttpConfig.looksLikeSecretHeaderKey(value);
        _errorText = null;
      });
    } else if (_errorText != null) {
      setState(() => _errorText = null);
    }
  }

  void _addHeader() {
    final error = ref.read(networkSettingsProvider.notifier).setCustomHeader(
          _headerKeyController.text,
          _headerValueController.text,
          mask: _maskNewValue,
        );
    if (error != null) {
      setState(() => _errorText = error);
      return;
    }
    setState(() {
      _headerKeyController.clear();
      _headerValueController.clear();
      _userChangedMask = false;
      _maskNewValue = true;
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(networkSettingsProvider);
    final notifier = ref.read(networkSettingsProvider.notifier);
    final theme = Theme.of(context);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 600,
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(IconsaxPlusLinear.security_user),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Network & Security',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(IconsaxPlusBold.close_circle),
                  ),
                ],
              ),
              if (!kIsWeb && isTlsOverrideSupported) ...<Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Trust self-signed certificates'),
                  subtitle: const Text(
                    'Allow HTTPS connections using self-signed or custom CA certificates.',
                  ),
                  value: settings.allowSelfSignedCerts,
                  onChanged: notifier.setAllowSelfSignedCerts,
                ),
                if (settings.allowSelfSignedCerts)
                  const SettingsMessageBox(
                    'TLS certificate verification is disabled for HTTPS connections. Use only on trusted networks.',
                    messageType: MessageType.warning,
                  ),
                const Divider(),
              ],
              Text(
                'Custom HTTP Headers',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                'Attached to Jellyfin API, image, and Seerr requests '
                '(e.g. Cloudflare Access or proxy auth headers).',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (_errorText != null)
                SettingsMessageBox(
                  _errorText!,
                  messageType: MessageType.error,
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: <Widget>[
                  Expanded(
                    flex: 4,
                    child: OutlinedTextField(
                      label: 'Header name',
                      placeHolder: 'CF-Access-Client-Id',
                      controller: _headerKeyController,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      onChanged: _onKeyChanged,
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: OutlinedTextField(
                      label: 'Header value',
                      controller: _headerValueController,
                      autocorrect: false,
                      keyboardType: _maskNewValue ? TextInputType.visiblePassword : null,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _addHeader(),
                    ),
                  ),
                ],
              ),
              Row(
                children: <Widget>[
                  Expanded(
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          _userChangedMask = true;
                          _maskNewValue = !_maskNewValue;
                        });
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Checkbox(
                            value: _maskNewValue,
                            onChanged: (value) {
                              setState(() {
                                _userChangedMask = true;
                                _maskNewValue = value ?? true;
                              });
                            },
                          ),
                          const Flexible(child: Text('Mask secret value')),
                        ],
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _addHeader,
                    icon: const Icon(IconsaxPlusBold.add_circle, size: 18),
                    label: const Text('Add Header'),
                  ),
                ],
              ),
              if (settings.customHeaders.isNotEmpty) ...<Widget>[
                const Divider(),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Configured headers (${settings.customHeaders.length})',
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    TextButton(
                      onPressed: notifier.clearCustomHeaders,
                      child: Text(context.localized.clear),
                    ),
                  ],
                ),
                for (final entry in settings.customHeaders.entries)
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      dense: true,
                      title: Text(
                        entry.key,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        settings.isHeaderMasked(entry.key)
                            ? NetworkHttpConfig.maskHeaderValue(entry.value)
                            : entry.value,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          IconButton(
                            tooltip: settings.isHeaderMasked(entry.key) ? 'Reveal value' : 'Mask value',
                            icon: Icon(
                              settings.isHeaderMasked(entry.key)
                                  ? IconsaxPlusLinear.eye
                                  : IconsaxPlusLinear.eye_slash,
                            ),
                            onPressed: () => notifier.toggleHeaderMask(entry.key),
                          ),
                          IconButton(
                            tooltip: context.localized.delete,
                            icon: Icon(
                              IconsaxPlusLinear.trash,
                              color: theme.colorScheme.error,
                            ),
                            onPressed: () => notifier.removeCustomHeader(entry.key),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
