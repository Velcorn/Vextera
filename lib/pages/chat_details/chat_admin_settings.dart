import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/room_bridge.dart';
import 'package:extera_next/widgets/layouts/max_width_body.dart';
import 'package:extera_next/widgets/matrix.dart';

extension ChatDetailsSettings on Room {
  bool get showsGroupSettings => !isDirectChat && bridgeInfo.isEmpty;

  bool get showsAdminSettings =>
      showsGroupSettings &&
      (canChangeJoinRules || canChangeStateEvent(EventTypes.RoomPowerLevels));
}

class ChatAdminSettings extends StatelessWidget {
  final String roomId;

  const ChatAdminSettings({required this.roomId, super.key});

  @override
  Widget build(BuildContext context) {
    final room = Matrix.of(context).client.getRoomById(RoomId(roomId));
    final l10n = L10n.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.chatAdminSettings)),
      body: MaxWidthBody(
        child: room == null || !room.showsAdminSettings
            ? Center(child: Text(l10n.nothingFound))
            : Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: Text(l10n.accessAndVisibility),
                    enabled: room.canChangeJoinRules,
                    subtitle: Text(l10n.accessAndVisibilityDescription),
                    trailing: const Icon(Icons.chevron_right_outlined),
                    onTap: room.canChangeJoinRules
                        ? () => context.push('/rooms/$roomId/details/access')
                        : null,
                  ),
                  ListTile(
                    leading: const Icon(Icons.edit_attributes_outlined),
                    title: Text(l10n.chatPermissions),
                    enabled: room.canChangeStateEvent(
                      EventTypes.RoomPowerLevels,
                    ),
                    subtitle: Text(l10n.whoCanPerformWhichAction),
                    trailing: const Icon(Icons.chevron_right_outlined),
                    onTap: room.canChangeStateEvent(EventTypes.RoomPowerLevels)
                        ? () =>
                              context.push('/rooms/$roomId/details/permissions')
                        : null,
                  ),
                ],
              ),
      ),
    );
  }
}
