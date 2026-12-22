import 'package:flutter/services.dart';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/local_room_name_extension.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/msc4584_soft_ignore.dart';
import 'package:extera_next/utils/room_bridge.dart';
import 'package:extera_next/widgets/avatar.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'chat_quick_switcher.dart';

class ChatQuickSwitcherShortcut extends StatefulWidget {
  final Widget child;

  const ChatQuickSwitcherShortcut({super.key, required this.child});

  @override
  State<ChatQuickSwitcherShortcut> createState() =>
      _ChatQuickSwitcherShortcutState();
}

class _ChatQuickSwitcherShortcutState extends State<ChatQuickSwitcherShortcut> {
  bool _isOpen = false;

  bool _canOpenRoom(Room room) =>
      !room.isSpace &&
      (room.membership == Membership.join ||
          room.membership == Membership.invite) &&
      filterSoftIgnoredRooms(room);

  QuickSwitchRoom _roomOption(Room room, MatrixLocals locals) {
    final name = room.vexteraDisplayname(locals);
    return QuickSwitchRoom(
      id: '${room.client.clientName}:${room.id}',
      name: name,
      lastActivity: room.latestEventReceivedTime,
      bridgeLabel: room.bridgeLabel,
      unreadCount: room.notificationCount,
      markedUnread: room.markedUnread,
      avatar: Avatar(
        name: name,
        client: room.client,
        size: 34,
        mxContent:
            room.membership == Membership.invite &&
                AppSettings.hideAvatarsInInvites.value
            ? null
            : room.avatar,
      ),
    );
  }

  void _closeDialog(BuildContext context, [Room? room]) {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(room);
    }
  }

  Future<void> _openSwitcher() async {
    if (_isOpen) return;

    final matrix = Matrix.of(context);
    final locals = MatrixLocals(L10n.of(context));
    final rooms = {
      for (final client in matrix.chatListClients)
        for (final room in client.rooms.where(_canOpenRoom))
          _roomOption(room, locals): room,
    };
    _isOpen = true;
    try {
      final selected = await showDialog<Room>(
        context: context,
        builder: (context) => ChatQuickSwitcher(
          rooms: rooms.keys.toList(),
          onClose: () => _closeDialog(context),
          onOpen: (option) => _closeDialog(context, rooms[option]),
        ),
      );
      if (!mounted || selected == null || !selected.client.isLogged()) return;
      final room = selected.client.getRoomById(selected.id);
      if (room == null || !_canOpenRoom(room)) return;
      if (matrix.client != room.client) matrix.setActiveClient(room.client);
      context.go('/rooms/${Uri.encodeComponent(room.id)}');
    } finally {
      _isOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.keyK,
          control: true,
          includeRepeats: false,
        ): _openSwitcher,
        if (Theme.of(context).platform == TargetPlatform.macOS)
          const SingleActivator(
            LogicalKeyboardKey.keyK,
            meta: true,
            includeRepeats: false,
          ): _openSwitcher,
      },
      child: widget.child,
    );
  }
}
