import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/widgets/avatar.dart';

Future<Client?> showAccountChooserDialog({
  required BuildContext context,
  required List<Client> clients,
}) =>
    showAdaptiveDialog<Client>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 256),
          child: Text(L10n.of(context).continueAs),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 256),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final client in clients)
                        FutureBuilder<Profile?>(
                          future: client.fetchOwnProfile(),
                          builder: (context, snapshot) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Avatar(
                              mxContent: snapshot.data?.avatarUrl,
                              name: snapshot.data?.displayName ??
                                  client.userID!.localpart,
                              size: 32,
                              client: client,
                            ),
                            title: Text(
                              snapshot.data?.displayName ??
                                  client.userID!.localpart,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              client.userID!,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.of(context).pop(client),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24.0),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(L10n.of(context).cancel),
          ),
        ],
      ),
    );
