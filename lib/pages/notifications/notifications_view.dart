import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat/events/message.dart';
import 'package:extera_next/pages/chat_list/search_title.dart';
import 'package:extera_next/pages/notifications/notifications.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/local_room_name_extension.dart';
import 'package:extera_next/widgets/layouts/max_width_body.dart';
import 'package:extera_next/widgets/matrix.dart';

class NotificationsView extends StatelessWidget {
  final NotificationsController controller;
  const NotificationsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final theme = Theme.of(context);
    final colors = [theme.secondaryBubbleColor, theme.bubbleColor];

    return Scaffold(
      appBar: AppBar(title: Text(L10n.of(context).notifications)),
      body: MaxWidthBody(
        child: Column(
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: SegmentedButton<bool>(
                  showSelectedIcon:
                      false, // Cleaner look for text-only segments
                  segments: [
                    ButtonSegment<bool>(
                      value: false,
                      label: Text(L10n.of(context).all),
                      icon: const Icon(Icons.all_inbox),
                    ),
                    ButtonSegment<bool>(
                      value: true,
                      label: Text(L10n.of(context).mentions),
                      icon: const Icon(Icons.alternate_email),
                    ),
                  ],
                  selected: {controller.showOnlyMentions},
                  onSelectionChanged: (Set<bool> newSelection) {
                    controller.setOnlyMentions(newSelection.first);
                  },
                ),
              ),
            ),
            controller.notifications == null ||
                    controller.notifications!.isEmpty
                ? const Center(child: CircularProgressIndicator.adaptive())
                : ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: controller.notifications!.length,
                    itemBuilder: (context, i) {
                      final notification = controller.notifications![i];
                      final showRoomName =
                          i == 0 ||
                          controller.notifications![i - 1].roomId !=
                              notification.roomId;
                      var room = client.getRoomById(
                        RoomId(notification.roomId),
                      );

                      room ??= Room(
                        id: RoomId(notification.roomId),
                        client: client,
                      );

                      final event = Event.fromMatrixEvent(
                        notification.event,
                        room,
                      );

                      final message = Message(
                        event,
                        colors: colors,
                        onInfoTab: (Event ev) => {},
                        onMention: () => {},
                        onSelect: (Event ev, Offset? tapPosition) {
                          if (ev.relationshipType != RelationshipTypes.thread) {
                            context.push(
                              "/rooms/${notification.roomId}?event=${ev.eventId}",
                            );
                          } else {
                            context.push(
                              "/rooms/${notification.roomId}/threads/${ev.relationshipEventId}?event=${ev.eventId}",
                            );
                          }
                        },
                        onSwipe: (Event? ev) => {},
                        scrollToEventId: (String p0, String? p1) => {},
                        timeline: RoomTimeline(
                          room: room,
                          chunk: TimelineChunk(events: [event]),
                        ),
                        animateIn: false,
                        displayReadMarker: false,
                        highlightMarker: false,
                        longPressSelect: false,
                        selected: false,
                        wallpaperMode: false,
                        gradient: false,
                      );

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showRoomName)
                            SearchTitle(
                              title: room.vexteraDisplayname(),
                              icon: const Icon(Icons.chat_bubble_outline),
                            ),
                          message,
                        ],
                      );
                    },
                  ),
            if (controller.notifications != null &&
                controller.notifications!.isNotEmpty)
              FilledButton(
                onPressed: controller.loadNotifications,
                child: controller.isLoadingNotifications
                    ? const LinearProgressIndicator()
                    : Text(L10n.of(context).loadMore),
              ),
          ],
        ),
      ),
    );
  }
}
