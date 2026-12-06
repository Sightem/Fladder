import 'package:material_ui/material_ui.dart';

import 'package:iconsax_plus/iconsax_plus.dart';

import 'package:fladder/screens/shared/fladder_notification_overlay.dart';
import 'package:fladder/screens/shared/outlined_text_field.dart';
import 'package:fladder/util/deep_link_helper.dart';
import 'package:fladder/util/localization_helper.dart';

Future<void> showConnectLinkDialog(
  BuildContext context,
  Function(AuthLinkData link) initLink,
) {
  return showDialog(
    context: context,
    builder: (context) => _ConnectLinkDialog(initLink: initLink),
  );
}

class _ConnectLinkDialog extends StatefulWidget {
  final Function(AuthLinkData link) initLink;

  const _ConnectLinkDialog({required this.initLink});

  @override
  State<_ConnectLinkDialog> createState() => _ConnectLinkDialogState();
}

class _ConnectLinkDialogState extends State<_ConnectLinkDialog> {
  final TextEditingController _textController = TextEditingController();

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 400),
      child: AlertDialog(
        title: Row(
          spacing: 8,
          children: [
            Expanded(child: Text(context.localized.connectWithAuthLink)),
            IconButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              icon: const Icon(IconsaxPlusBold.close_square),
            )
          ],
        ),
        content: Column(
          spacing: 4,
          children: [
            OutlinedTextField(
              controller: _textController,
              placeHolder: context.localized.pasteFladderAuthLink,
            ),
            Text(
              context.localized.authLinkDesc,
            )
          ],
        ),
        scrollable: true,
        actions: [
          FilledButton(
            onPressed: () {
              final link = _textController.text;
              final data = AuthLinkData.parse(link);
              if (data != null) {
                widget.initLink(data);
              } else {
                FladderSnack.show(context.localized.invalidAuthLink);
              }
              Navigator.of(context).pop();
            },
            child: Text(context.localized.connect),
          )
        ],
      ),
    );
  }
}
