import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';
import 'package:extera_next/widgets/layouts/max_width_body.dart';
import '../../widgets/matrix.dart';
import 'settings_soft_ignore_list.dart';

class SettingsSoftIgnoreListView extends StatelessWidget {
  final SettingsSoftIgnoreListController controller;

  const SettingsSoftIgnoreListView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final client = Matrix.of(context).client;
    return Scaffold(
      appBar: AppBar(
        leading: const Center(child: BackButton()),
        title: Text(L10n.of(context).softIgnoredUsers),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: controller.controller,
                    autocorrect: false,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => controller.softIgnoreUser(context),
                    decoration: InputDecoration(
                      errorText: controller.errorText,
                      hintText: '@bad_guy:domain.abc',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      labelText: L10n.of(context).softIgnoreUsername,
                      suffixIcon: IconButton(
                        tooltip: L10n.of(context).ignoreUser,
                        icon: const Icon(Icons.add),
                        onPressed: () => controller.softIgnoreUser(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    L10n.of(context).softIgnoreListDescription,
                    style: const TextStyle(color: Colors.orange),
                  ),
                ],
              ),
            ),
            Divider(color: theme.dividerColor),
            Expanded(
              child: StreamBuilder<Object>(
                stream: client.onSync.stream.where(
                  (syncUpdate) =>
                      syncUpdate.accountData?.any(
                        (accountData) =>
                            accountData.type == softIgnoreEventType,
                      ) ??
                      false,
                ),
                builder: (context, snapshot) {
                  final softIgnoredUsers = client.softIgnoredUsers;
                  return ListView.builder(
                    itemCount: softIgnoredUsers.length,
                    itemBuilder: (c, i) => FutureBuilder<Profile>(
                      future: client.getProfileFromUserId(
                        UserId(softIgnoredUsers[i]),
                      ),
                      builder: (c, s) => ListTile(
                        leading: Avatar(
                          mxContent: s.data?.avatarUrl ?? Uri.parse(''),
                          name: s.data?.displayName ?? softIgnoredUsers[i],
                        ),
                        title: Text(s.data?.displayName ?? softIgnoredUsers[i]),
                        subtitle: Text(s.data?.userId ?? softIgnoredUsers[i]),
                        trailing: IconButton(
                          tooltip: L10n.of(context).delete,
                          icon: const Icon(Icons.delete_outlined),
                          onPressed: () => showFutureLoadingDialog(
                            context: context,
                            future: () => client.removeSoftIgnoreUser(
                              softIgnoredUsers[i],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
