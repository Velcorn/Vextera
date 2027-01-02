import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_list/chat_list.dart';
import 'package:extera_next/utils/add_account.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/list_divider.dart';
import 'package:extera_next/widgets/matrix.dart';

class SettingsAccountsSection extends StatelessWidget {
  const SettingsAccountsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final matrix = Matrix.of(context);
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final remaining = matrix.widget.clients.where((c) => c.isLogged()).toSet();
    final bundles = matrix.accountBundles.entries.toList()
      ..sort(
        (a, b) => (a.key!.isValidMatrixIdStrict() ? 0 : 1).compareTo(
          b.key!.isValidMatrixIdStrict() ? 0 : 1,
        ),
      );
    final rows = <Widget>[];
    for (final bundle in bundles) {
      final clients = bundle.value
          .whereType<Client>()
          .where(remaining.remove)
          .toList();
      if (clients.isEmpty) continue;
      if (bundle.value.length != 1 || clients.single.userID != bundle.key) {
        rows.add(ListTile(title: Text(bundle.key!)));
      }
      for (final client in clients) {
        rows.add(_accountTile(client, matrix.client));
        rows.add(const ListDivider());
      }
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        clipBehavior: Clip.hardEdge,
        child: Column(
          children: [
            ListTile(
              title: Text(
                l10n.accounts,
                style: TextStyle(
                  color: theme.colorScheme.secondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ...rows,
            for (final client in remaining) ...[
              _accountTile(client, matrix.client),
              const ListDivider(),
            ],
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(l10n.addAccount),
              onTap: () => addAccount(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _accountTile(Client client, Client activeClient) {
    final mxid = client.userID!;
    final isActive = client == activeClient;
    return FutureBuilder<Profile>(
      key: ObjectKey(client),
      future: client.fetchOwnProfile(),
      builder: (context, snapshot) {
        final name = snapshot.data?.displayName ?? mxid.localpart;
        return ListTile(
          leading: Avatar(
            mxContent: snapshot.data?.avatarUrl,
            name: name,
            size: 32,
            client: client,
          ),
          title: Text(name),
          subtitle: Text(mxid),
          trailing: isActive ? const Icon(Icons.check) : null,
          onTap: isActive
              ? null
              : () => ChatListController.switchAccount(
                  context,
                  client,
                  goToRooms: false,
                ),
        );
      },
    );
  }
}
