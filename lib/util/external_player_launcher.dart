import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iconsax_plus/iconsax_plus.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;

import 'package:fladder/models/item_base_model.dart';
import 'package:fladder/models/items/audio_model.dart';
import 'package:fladder/providers/api_provider.dart';
import 'package:fladder/providers/theme_song_provider.dart';
import 'package:fladder/providers/user_provider.dart';
import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/util/clipboard_helper.dart';
import 'package:fladder/widgets/shared/modal_bottom_sheet.dart';

/// Supported external player targets across Apple, Android, and Desktop.
enum ExternalPlayerId {
  infuse,
  vlcApple,
  outplayer,
  senplayer,
  vlcAndroid,
  systemChooser,
  systemDefault,
  copyUrl,
}

class ExternalPlayerOption {
  final ExternalPlayerId id;
  final String label;
  final String subtitle;
  final IconData icon;

  const ExternalPlayerOption({
    required this.id,
    required this.label,
    required this.subtitle,
    required this.icon,
  });
}

/// Builds a Jellyfin direct stream URL (`Static=true` + `api_key`) for [itemId].
String? buildDirectStreamUrl({
  required String baseUrl,
  required String itemId,
  required String token,
  String? mediaSourceId,
  bool isAudio = false,
}) {
  if (baseUrl.trim().isEmpty || itemId.trim().isEmpty || token.trim().isEmpty) {
    return null;
  }

  final effectiveMediaSourceId =
      mediaSourceId != null && mediaSourceId.trim().isNotEmpty ? mediaSourceId.trim() : itemId.trim();

  final uri = buildServerUriFromBase(
    baseUrl,
    pathSegments: <String>[isAudio ? 'Audio' : 'Videos', itemId.trim(), 'stream'],
    queryParameters: <String, String?>{
      'Static': 'true',
      'mediaSourceId': effectiveMediaSourceId,
      'api_key': token.trim(),
    },
  );
  return uri?.toString();
}

/// Resolves the direct stream URL for [item] using the active server URL and
/// user credentials.
String? resolveDirectStreamUrl(WidgetRef ref, ItemBaseModel item) {
  final user = ref.read(userProvider);
  final token = user?.credentials.token ?? '';
  final serverUrl = ref.read(serverUrlProvider);
  final baseUrl = (serverUrl != null && serverUrl.isNotEmpty) ? serverUrl : (user?.credentials.url ?? '');
  final mediaSourceId = item.streamModel?.currentVersionStream?.id;

  return buildDirectStreamUrl(
    baseUrl: baseUrl,
    itemId: item.id,
    token: token,
    mediaSourceId: mediaSourceId,
    isAudio: item is AudioModel || item.type == FladderItemType.audio,
  );
}

/// Constructs the launch [Uri] for [playerId] targeting [streamUrl], or `null`
/// for clipboard copy / invalid stream URLs.
Uri? buildExternalPlayerUri(ExternalPlayerId playerId, String streamUrl) {
  final trimmed = streamUrl.trim();
  if (trimmed.isEmpty) return null;
  final parsedStream = Uri.tryParse(trimmed);
  final scheme = parsedStream?.scheme.toLowerCase();
  if (parsedStream == null || (scheme != 'http' && scheme != 'https') || parsedStream.host.isEmpty) {
    return null;
  }

  final encoded = Uri.encodeComponent(trimmed);
  return switch (playerId) {
    ExternalPlayerId.infuse => Uri.parse('infuse://x-callback-url/play?url=$encoded'),
    ExternalPlayerId.vlcApple => Uri.parse('vlc-x-callback://x-callback-url/stream?url=$encoded'),
    ExternalPlayerId.outplayer => Uri.parse('outplayer://x-callback-url/play?url=$encoded'),
    ExternalPlayerId.senplayer => Uri.parse('senplayer://x-callback-url/play?url=$encoded'),
    ExternalPlayerId.vlcAndroid => _buildAndroidVlcUri(trimmed, parsedStream),
    ExternalPlayerId.systemChooser || ExternalPlayerId.systemDefault => parsedStream,
    ExternalPlayerId.copyUrl => null,
  };
}

Uri _buildAndroidVlcUri(String streamUrl, Uri parsedStream) {
  // VLC on Android accepts vlc://<host>/<path> for HTTP streams; for HTTPS,
  // Dart's Uri.parse strips the empty-port colon in `vlc://https://...`, so
  // fall back to launching the HTTPS stream URI externally.
  if (parsedStream.scheme.toLowerCase() == 'http') {
    final withoutScheme = streamUrl.replaceFirst(RegExp(r'^http://', caseSensitive: false), '');
    return Uri.parse('vlc://$withoutScheme');
  }
  return parsedStream;
}

/// Returns the platform-appropriate list of external player options.
List<ExternalPlayerOption> externalPlayerOptionsForPlatform({
  required TargetPlatform platform,
  required bool isWeb,
}) {
  if (!isWeb && (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)) {
    return const <ExternalPlayerOption>[
      ExternalPlayerOption(
        id: ExternalPlayerId.infuse,
        label: 'Infuse',
        subtitle: 'Open in Infuse via x-callback-url',
        icon: IconsaxPlusLinear.video_play,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.vlcApple,
        label: 'VLC',
        subtitle: 'Open in VLC media player',
        icon: IconsaxPlusLinear.play,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.outplayer,
        label: 'Outplayer',
        subtitle: 'Open in Outplayer',
        icon: IconsaxPlusLinear.video_circle,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.senplayer,
        label: 'SenPlayer',
        subtitle: 'Open in SenPlayer',
        icon: IconsaxPlusLinear.video_square,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.copyUrl,
        label: 'Copy Direct Stream URL',
        subtitle: 'Copy authenticated stream URL to clipboard',
        icon: IconsaxPlusLinear.link_21,
      ),
    ];
  }

  if (!isWeb && platform == TargetPlatform.android) {
    return const <ExternalPlayerOption>[
      ExternalPlayerOption(
        id: ExternalPlayerId.vlcAndroid,
        label: 'VLC',
        subtitle: 'Open in VLC for Android',
        icon: IconsaxPlusLinear.play,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.systemChooser,
        label: 'MPV / System Chooser',
        subtitle: 'Open with mpv or another installed player',
        icon: IconsaxPlusLinear.export_1,
      ),
      ExternalPlayerOption(
        id: ExternalPlayerId.copyUrl,
        label: 'Copy Direct Stream URL',
        subtitle: 'Copy authenticated stream URL to clipboard',
        icon: IconsaxPlusLinear.link_21,
      ),
    ];
  }

  return const <ExternalPlayerOption>[
    ExternalPlayerOption(
      id: ExternalPlayerId.systemDefault,
      label: 'System Default Player',
      subtitle: 'Open stream URL with external application',
      icon: IconsaxPlusLinear.export_1,
    ),
    ExternalPlayerOption(
      id: ExternalPlayerId.copyUrl,
      label: 'Copy Direct Stream URL',
      subtitle: 'Copy authenticated stream URL to clipboard',
      icon: IconsaxPlusLinear.link_21,
    ),
  ];
}

/// Launches [option] for [streamUrl] or copies [streamUrl] to the clipboard.
Future<bool> launchExternalPlayerOption(
  BuildContext context,
  ExternalPlayerOption option,
  String streamUrl,
) async {
  if (option.id == ExternalPlayerId.copyUrl) {
    await context.copyToClipboard(streamUrl);
    return true;
  }

  final uri = buildExternalPlayerUri(option.id, streamUrl);
  if (uri == null) {
    if (context.mounted) {
      FladderSnack.show('Could not build stream URL for ${option.label}.', context: context);
    }
    return false;
  }

  try {
    final canLaunch = await url_launcher.canLaunchUrl(uri);
    if (!canLaunch) {
      if (context.mounted) {
        FladderSnack.show('${option.label} is not installed or unavailable.', context: context);
      }
      return false;
    }

    final launched = await url_launcher.launchUrl(
      uri,
      mode: url_launcher.LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      FladderSnack.show('Failed to open ${option.label}.', context: context);
    }
    return launched;
  } catch (_) {
    if (context.mounted) {
      FladderSnack.show('Failed to open ${option.label}.', context: context);
    }
    return false;
  }
}

/// Displays a platform-aware external player picker sheet for [item].
Future<void> showExternalPlayerPicker(
  BuildContext context,
  WidgetRef ref,
  ItemBaseModel item,
) async {
  final streamUrl = resolveDirectStreamUrl(ref, item);
  if (streamUrl == null) {
    FladderSnack.show('Direct stream URL is unavailable for this item.', context: context);
    return;
  }

  unawaited(ref.read(themeSongPlayerProvider.notifier).stopImmediate());

  final options = externalPlayerOptionsForPlatform(
    platform: defaultTargetPlatform,
    isWeb: kIsWeb,
  );

  await showBottomSheetPill(
    context: context,
    item: item,
    content: (sheetContext, scrollController) => ListView.builder(
      controller: scrollController,
      shrinkWrap: true,
      itemCount: options.length + 1,
      itemBuilder: (itemContext, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'Open in External Player',
              style: Theme.of(itemContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
          );
        }
        final option = options[index - 1];
        return ListTile(
          leading: Icon(option.icon),
          title: Text(option.label),
          subtitle: Text(option.subtitle),
          onTap: () async {
            Navigator.of(sheetContext).pop();
            if (context.mounted) {
              await launchExternalPlayerOption(context, option, streamUrl);
            }
          },
        );
      },
    ),
  );
}
